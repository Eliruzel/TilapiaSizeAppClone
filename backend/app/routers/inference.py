"""YOLO detection and OpenCV image measurement for uploaded fish images."""

import os
from functools import lru_cache
from io import BytesIO
from pathlib import Path
from threading import Lock

from fastapi import APIRouter, Body, HTTPException, Query
import cv2
import numpy as np
from PIL import Image, ImageOps, UnidentifiedImageError

router = APIRouter(tags=["Detection"])

BACKEND_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_MODEL_PATH = (
    BACKEND_ROOT
    / "runs"
    / "detect"
    / "training"
    / "tilapia_hard_negatives"
    / "weights"
    / "last.pt"
)
MODEL_PATH = Path(
    os.getenv("TILAPIA_DETECTION_MODEL", str(DEFAULT_MODEL_PATH))
).expanduser()
if not MODEL_PATH.is_absolute():
    MODEL_PATH = BACKEND_ROOT / MODEL_PATH

MAX_IMAGE_BYTES = 10 * 1024 * 1024
ALLOWED_REFERENCE_LENGTHS_CM = (10.0,)
FIXED_REFERENCE_LENGTH_MM = 100.0
SAM2_MODEL_NAME = os.getenv("TILAPIA_SAM2_MODEL", str(BACKEND_ROOT / "models/pretrained/sam2.1_t.pt"))
_sam_lock = Lock()
DEFAULT_SEGMENTATION_MODEL_PATH = (
    BACKEND_ROOT
    / "runs"
    / "segment"
    / "tilapia_seg_v1-2"
    / "weights"
    / "best.pt"
)
SEGMENTATION_MODEL_PATH = Path(
    os.getenv("TILAPIA_SEGMENTATION_MODEL", str(DEFAULT_SEGMENTATION_MODEL_PATH))
).expanduser()
if not SEGMENTATION_MODEL_PATH.is_absolute():
    SEGMENTATION_MODEL_PATH = BACKEND_ROOT / SEGMENTATION_MODEL_PATH
ARUCO_MARKER_ID = int(os.getenv("TILAPIA_ARUCO_MARKER_ID", "0"))
ARUCO_MARKER_SIDE_MM = float(os.getenv("TILAPIA_ARUCO_MARKER_SIDE_MM", "50"))


def _size_category(length_mm: float) -> str:
    if length_mm <= 200:
        return "Small"
    if length_mm <= 280:
        return "Medium"
    return "Large"


@lru_cache(maxsize=1)
def _load_segmentation_model():
    if not SEGMENTATION_MODEL_PATH.is_file():
        raise HTTPException(
            status_code=503,
            detail=f"Segmentation model was not found at {SEGMENTATION_MODEL_PATH}.",
        )

    from ultralytics import YOLO

    return YOLO(str(SEGMENTATION_MODEL_PATH))


def _segmentation_masks(image: Image.Image, confidence: float = 0.25) -> tuple[list[dict], list[np.ndarray]]:
    """Run the trained instance segmenter and return boxes with full-size masks."""
    try:
        result = _load_segmentation_model().predict(
            source=image,
            imgsz=640,
            conf=confidence,
            retina_masks=True,
            device="cpu",
            verbose=False,
        )[0]
    except Exception as exc:
        raise HTTPException(
            status_code=503,
            detail="The trained tilapia segmentation model could not process this image.",
        ) from exc

    height, width = image.height, image.width
    if result.masks is None or result.boxes is None or len(result.boxes) == 0:
        return [], []

    boxes = result.boxes.xyxy.cpu().numpy()
    masks = result.masks.data.cpu().numpy()
    segmentation_boxes = []
    full_size_masks = []
    for coords, raw_mask in zip(boxes, masks):
        x1, y1, x2, y2 = (float(value) for value in coords)
        segmentation_boxes.append({"x1": x1, "y1": y1, "x2": x2, "y2": y2})
        if raw_mask.shape != (height, width):
            raw_mask = cv2.resize(
                raw_mask.astype(np.uint8), (width, height), interpolation=cv2.INTER_NEAREST
            )
        full_size_masks.append((raw_mask > 0).astype(np.uint8) * 255)
    return segmentation_boxes, full_size_masks


@lru_cache(maxsize=1)
def _load_sam2_model():
    from ultralytics import SAM

    return SAM(SAM2_MODEL_NAME)


def _refine_fish_mask(image: Image.Image, seed: np.ndarray) -> np.ndarray:
    contours, _ = cv2.findContours(seed, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    if not contours:
        raise HTTPException(status_code=422, detail="The segmenter returned an empty fish outline.")
    x, y, w, h = cv2.boundingRect(max(contours, key=cv2.contourArea))
    try:
        # The cached SAM predictor stores prompts on the instance.
        with _sam_lock:
            result = _load_sam2_model().predict(
                source=image, bboxes=[[x, y, x + w, y + h]], device="cpu", verbose=False
            )[0]
    except Exception as exc:
        raise HTTPException(status_code=503, detail="SAM2 could not refine the fish outline.") from exc
    if result.masks is None or len(result.masks) != 1:
        raise HTTPException(status_code=422, detail="SAM2 could not isolate the fish.")
    mask = result.masks.data[0].cpu().numpy().astype(np.uint8)
    if mask.shape != seed.shape:
        raise HTTPException(status_code=422, detail="SAM2 returned an outline at an unexpected resolution.")
    intersection = np.count_nonzero(cv2.bitwise_and(mask, seed))
    union = np.count_nonzero(cv2.bitwise_or(mask, seed))
    if intersection < 0.5 * union:
        raise HTTPException(status_code=422, detail="The segmentation and SAM2 fish outlines disagree.")
    return mask


def _box_iou(box: dict, candidate: dict) -> float:
    left = max(box["x1"], candidate["x1"])
    top = max(box["y1"], candidate["y1"])
    right = min(box["x2"], candidate["x2"])
    bottom = min(box["y2"], candidate["y2"])
    intersection = max(0.0, right - left) * max(0.0, bottom - top)
    area_a = max(0.0, box["x2"] - box["x1"]) * max(0.0, box["y2"] - box["y1"])
    area_b = max(0.0, candidate["x2"] - candidate["x1"]) * max(
        0.0, candidate["y2"] - candidate["y1"]
    )
    union = area_a + area_b - intersection
    return intersection / union if union > 0 else 0.0


def _pca_dimensions(
    mask: np.ndarray, point_transform: np.ndarray | None = None
) -> tuple[float, float]:
    """Project the segmented contour onto PCA axes, optionally in calibrated mm."""
    contours, _ = cv2.findContours(mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    if not contours:
        raise HTTPException(status_code=422, detail="SAM2 returned an empty fish mask.")
    contour = max(contours, key=cv2.contourArea)
    if cv2.contourArea(contour) < 25:
        raise HTTPException(status_code=422, detail="The segmented fish area is too small to measure.")
    points = contour.reshape(-1, 2).astype(np.float32)
    if point_transform is not None:
        points = cv2.perspectiveTransform(
            points.reshape(-1, 1, 2), point_transform
        ).reshape(-1, 2)
    mean, eigenvectors = cv2.PCACompute(points, mean=None, maxComponents=2)
    projected = cv2.PCAProject(points, mean, eigenvectors)
    spans = np.ptp(projected, axis=0)
    length_px, width_px = sorted((float(spans[0]), float(spans[1])), reverse=True)
    if length_px <= 0 or width_px <= 0:
        raise HTTPException(status_code=422, detail="Could not estimate fish dimensions from the mask.")
    return length_px, width_px


def _aruco_plane_calibration(image: Image.Image):
    """Return a pixel-to-mm homography for the configured square ArUco marker."""
    if not hasattr(cv2, "aruco") or ARUCO_MARKER_SIDE_MM <= 0:
        return None

    aruco = cv2.aruco
    dictionary = (
        aruco.getPredefinedDictionary(aruco.DICT_5X5_50)
        if hasattr(aruco, "getPredefinedDictionary")
        else aruco.Dictionary_get(aruco.DICT_5X5_50)
    )
    parameters = (
        aruco.DetectorParameters()
        if hasattr(aruco, "DetectorParameters")
        else aruco.DetectorParameters_create()
    )
    rgb = np.asarray(image)
    gray = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY)
    if hasattr(aruco, "ArucoDetector"):
        detector = aruco.ArucoDetector(dictionary, parameters)
        corners, marker_ids, _ = detector.detectMarkers(gray)
    else:  # Compatibility with older OpenCV releases.
        corners, marker_ids, _ = aruco.detectMarkers(
            gray, dictionary, parameters=parameters
        )

    if marker_ids is None:
        return None
    matches = np.flatnonzero(marker_ids.flatten() == ARUCO_MARKER_ID)
    if matches.size == 0:
        return None

    # If the marker appears more than once, use the clearest/largest instance.
    marker_corners = max(
        (corners[index].reshape(4, 2) for index in matches),
        key=lambda points: abs(cv2.contourArea(points.astype(np.float32))),
    ).astype(np.float32)
    perimeter_px = float(cv2.arcLength(marker_corners.reshape(-1, 1, 2), True))
    if perimeter_px < 40:
        return None

    side_mm = ARUCO_MARKER_SIDE_MM
    plane_corners_mm = np.array(
        [[0, 0], [side_mm, 0], [side_mm, side_mm], [0, side_mm]],
        dtype=np.float32,
    )
    pixel_to_plane_mm = cv2.getPerspectiveTransform(
        marker_corners, plane_corners_mm
    )
    average_pixels_per_mm = perimeter_px / (4.0 * side_mm)
    return pixel_to_plane_mm, perimeter_px, average_pixels_per_mm


@lru_cache(maxsize=1)
def _load_model():
    if not MODEL_PATH.is_file():
        raise HTTPException(
            status_code=503,
            detail=f"Detection model was not found at {MODEL_PATH}.",
        )

    from ultralytics import YOLO

    return YOLO(str(MODEL_PATH))


def _camera_scale(size: tuple[int, int]) -> tuple[float, str]:
    # Empirical scales for the calibrated 30 cm camera framings.
    camera_profiles = {
        (432, 432): (1.14, "fixed_camera_30cm_432"),
        (2976, 3968): (9.8, "fixed_camera_30cm_portrait"),
        (3968, 2976): (10.0, "fixed_camera_30cm_landscape"),
    }
    width, height = size
    for (native_width, native_height), (scale, source) in camera_profiles.items():
        if size == (native_width, native_height):
            return scale, source
        # Allow half a pixel of rounding on the shorter side during resize.
        if abs(width * native_height - height * native_width) <= max(native_width, native_height) / 2:
            ratio = max(size) / max(native_width, native_height)
            return scale * ratio, f"{source}_resized"
    raise HTTPException(status_code=422, detail="Unknown camera framing. Provide a 10 cm reference to measure this photo.")


def analyze_image(image_bytes: bytes, calibration: dict | None = None, *, live: bool = False) -> dict:
    """Detect with YOLO, match a trained segmentation mask, then measure with PCA."""
    if not image_bytes:
        raise HTTPException(status_code=400, detail="Choose an image first.")
    if len(image_bytes) > MAX_IMAGE_BYTES:
        raise HTTPException(
            status_code=413,
            detail="Image is too large. Choose an image under 10 MB.",
        )

    try:
        with Image.open(BytesIO(image_bytes)) as source:
            image = ImageOps.exif_transpose(source).convert("RGB")
            image_width, image_height = image.size
    except (UnidentifiedImageError, OSError, ValueError):
        raise HTTPException(
            status_code=415,
            detail="The uploaded file is not a supported image.",
        ) from None

    pixel_to_plane_mm = None
    if calibration is not None:
        reference_length_cm = float(calibration["reference_length_cm"])
        if not any(np.isclose(reference_length_cm, allowed) for allowed in ALLOWED_REFERENCE_LENGTHS_CM):
            raise HTTPException(
                status_code=422,
                detail="Use the fixed 10 cm calibration segment at the same camera height as the fish.",
            )
        start = np.array(calibration["start"], dtype=np.float32)
        end = np.array(calibration["end"], dtype=np.float32)
        if reference_length_cm <= 0:
            raise HTTPException(status_code=422, detail="Reference length must be greater than zero.")
        if np.any(start < 0) or np.any(end < 0) or start[0] >= image_width or end[0] >= image_width or start[1] >= image_height or end[1] >= image_height:
            raise HTTPException(status_code=422, detail="Calibration points must be inside the image.")
        reference_pixels = float(cv2.norm(start, end))
        if reference_pixels < 2:
            raise HTTPException(status_code=422, detail="Choose two distinct points on the calibration reference.")
        reference_length_mm = reference_length_cm * 10.0
        pixels_per_mm = reference_pixels / reference_length_mm
        effective_calibration = {
            "reference_length_cm": reference_length_cm,
            "reference_length_mm": reference_length_mm,
            "reference_pixels": reference_pixels,
            "pixels_per_mm": pixels_per_mm,
            "source": "image_reference",
        }
    else:
        marker_calibration = _aruco_plane_calibration(image)
        if marker_calibration is not None:
            pixel_to_plane_mm, marker_perimeter_px, pixels_per_mm = marker_calibration
            effective_calibration = {
                "source": "aruco_marker",
                "marker_id": ARUCO_MARKER_ID,
                "marker_side_cm": round(ARUCO_MARKER_SIDE_MM / 10.0, 2),
                "marker_perimeter_pixels": round(marker_perimeter_px, 2),
                "pixels_per_mm": pixels_per_mm,
            }
        else:
            pixels_per_mm, scale_source = _camera_scale(image.size)
            effective_calibration = {
                "reference_length_cm": FIXED_REFERENCE_LENGTH_MM / 10.0,
                "reference_length_mm": FIXED_REFERENCE_LENGTH_MM,
                "reference_pixels": round(FIXED_REFERENCE_LENGTH_MM * pixels_per_mm, 8),
                "pixels_per_mm": pixels_per_mm,
                "source": scale_source,
            }

    model = _load_model()
    # This temporary test route runs inference inline to avoid a second copy
    # of the image and keep the local single-user flow simple.
    try:
        results = model.predict(
            source=image,
            imgsz=640,
            conf=0.80 if live else 0.35,
            device="cpu",
            verbose=False,
        )
    except Exception as exc:
        raise HTTPException(
            status_code=503,
            detail="The tilapia detection model could not process this image.",
        ) from exc

    detections = []
    result = results[0]
    if result.boxes is not None:
        boxes = result.boxes
        coordinates = boxes.xyxy.cpu().tolist()
        confidences = boxes.conf.cpu().tolist()
        class_ids = boxes.cls.cpu().tolist()
        candidates = []
        for coords, confidence, class_id in zip(
            coordinates, confidences, class_ids
        ):
            class_id = int(class_id)
            if live and result.names[class_id].strip().lower() != "tilapia":
                continue
            x1, y1, x2, y2 = (float(value) for value in coords)
            detection = {
                    "class_id": class_id,
                    "class_name": result.names[class_id],
                    "confidence": round(float(confidence), 4),
                    "box": {
                        "x1": round(x1, 2),
                        "y1": round(y1, 2),
                        "x2": round(x2, 2),
                        "y2": round(y2, 2),
                    },
                }
            candidates.append(detection)

        segmentation_boxes, segmentation_masks = (
            _segmentation_masks(image, 0.65 if live else 0.25) if candidates else ([], [])
        )
        # Reserve the strongest overlaps first so adjacent fish cannot share an outline.
        pairs = sorted(
            ((_box_iou(candidate["box"], box), i, j)
             for i, candidate in enumerate(candidates)
             for j, box in enumerate(segmentation_boxes)),
            reverse=True,
        )
        matches = {}
        used_masks = set()
        for overlap, i, j in pairs:
            if overlap < (0.50 if live else 0.30):
                break
            if i not in matches and j not in used_masks:
                matches[i] = j
                used_masks.add(j)
        if candidates and not matches and not live:
            raise HTTPException(status_code=422, detail="Could not isolate a detected tilapia for measurement.")
        for i, detection in enumerate(candidates):
            if i not in matches:
                continue
            try:
                mask = _refine_fish_mask(image, segmentation_masks[matches[i]])
                length_pixels, width_pixels = _pca_dimensions(mask)
            except HTTPException as error:
                if live and error.status_code == 422:
                    continue
                raise
            detection["measurement_method"] = "segmentation_sam2_opencv_pca"
            detection["length_pixels"] = round(length_pixels, 2)
            detection["width_pixels"] = round(width_pixels, 2)
            if pixel_to_plane_mm is not None:
                length_mm, width_mm = _pca_dimensions(mask, pixel_to_plane_mm)
            else:
                length_mm = length_pixels / pixels_per_mm
                width_mm = width_pixels / pixels_per_mm
            detection["length_mm"] = round(length_mm, 1)
            detection["width_mm"] = round(width_mm, 1)
            detection["length_cm"] = round(length_mm / 10.0, 2)
            detection["width_cm"] = round(width_mm / 10.0, 2)
            detection["size_category"] = _size_category(length_mm)
            detection["measurement_unit"] = "cm"
            detections.append(detection)

    return {
        "image_width": image_width,
        "image_height": image_height,
        "count": len(detections),
        "detections": detections,
        "saved": False,
        "calibration": {
            **effective_calibration,
            "pixels_per_mm": round(pixels_per_mm, 4),
        },
    }


@router.post("/detect")
def detect_tilapia(
    image_bytes: bytes = Body(..., media_type="application/octet-stream"),
    reference_length_cm: float | None = Query(default=None, gt=0, le=100),
    reference_start_x: float | None = Query(default=None, ge=0),
    reference_start_y: float | None = Query(default=None, ge=0),
    reference_end_x: float | None = Query(default=None, ge=0),
    reference_end_y: float | None = Query(default=None, ge=0),
):
    """Detect tilapia and estimate its dimensions in centimeters."""
    values = (
        reference_length_cm,
        reference_start_x,
        reference_start_y,
        reference_end_x,
        reference_end_y,
    )
    calibration = None
    if any(value is not None for value in values):
        if any(value is None for value in values):
            raise HTTPException(
                status_code=422,
                detail="Provide the fixed 10 cm reference and both marked endpoints.",
            )
        calibration = {
            "reference_length_cm": reference_length_cm,
            "start": [reference_start_x, reference_start_y],
            "end": [reference_end_x, reference_end_y],
        }
    return analyze_image(image_bytes, calibration)

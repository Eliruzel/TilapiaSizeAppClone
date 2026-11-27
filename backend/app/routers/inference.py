"""YOLO detection and OpenCV image measurement for uploaded fish images."""

import os
from functools import lru_cache
from io import BytesIO
from pathlib import Path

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
# User-provided fixed camera calibration: 100 mm spans 377.95275591 pixels.
FIXED_REFERENCE_LENGTH_MM = 100.0
FIXED_REFERENCE_LENGTH_PIXELS = 377.95275591
FIXED_PIXELS_PER_MM = FIXED_REFERENCE_LENGTH_PIXELS / FIXED_REFERENCE_LENGTH_MM
SAM2_MODEL_NAME = os.getenv("TILAPIA_SAM2_MODEL", "sam2.1_t.pt")
ARUCO_MARKER_ID = int(os.getenv("TILAPIA_ARUCO_MARKER_ID", "0"))
ARUCO_MARKER_SIDE_MM = float(os.getenv("TILAPIA_ARUCO_MARKER_SIDE_MM", "50"))


def _size_category(length_mm: float) -> str:
    if length_mm <= 200:
        return "Small"
    if 210 <= length_mm <= 280:
        return "Medium"
    if length_mm >= 290:
        return "Large"
    # The provided bands leave 200–210 mm and 280–290 mm gaps for review.
    return "Needs review"


@lru_cache(maxsize=1)
def _load_segmenter():
    from ultralytics import SAM

    return SAM(SAM2_MODEL_NAME)


def _sam2_mask(image: Image.Image, box: dict) -> np.ndarray:
    """Prompt SAM2 with a YOLO box and return its full-resolution binary mask."""
    try:
        result = _load_segmenter().predict(
            source=image,
            bboxes=[[box["x1"], box["y1"], box["x2"], box["y2"]]],
            device="cpu",
            verbose=False,
        )[0]
    except Exception as exc:
        raise HTTPException(
            status_code=503,
            detail=(
                f"SAM2 segmentation could not run. Ensure '{SAM2_MODEL_NAME}' is available "
                "and the installed Ultralytics version supports SAM2."
            ),
        ) from exc

    if result.masks is None or result.masks.data.shape[0] == 0:
        raise HTTPException(status_code=422, detail="SAM2 could not isolate the detected fish.")
    mask = result.masks.data[0].cpu().numpy().astype(np.uint8)
    height, width = image.height, image.width
    if mask.shape != (height, width):
        mask = cv2.resize(mask, (width, height), interpolation=cv2.INTER_NEAREST)
    return (mask > 0).astype(np.uint8) * 255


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


def analyze_image(image_bytes: bytes, calibration: dict | None = None) -> dict:
    """Detect with YOLO, segment with SAM2, then measure the mask with PCA."""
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

    pixels_per_mm = FIXED_PIXELS_PER_MM
    pixel_to_plane_mm = None
    effective_calibration = {
        "reference_length_cm": FIXED_REFERENCE_LENGTH_MM / 10.0,
        "reference_length_mm": FIXED_REFERENCE_LENGTH_MM,
        "reference_pixels": FIXED_REFERENCE_LENGTH_PIXELS,
        "pixels_per_mm": FIXED_PIXELS_PER_MM,
        "source": "fixed_camera_setup",
    }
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

    model = _load_model()
    # This temporary test route runs inference inline to avoid a second copy
    # of the image and keep the local single-user flow simple.
    try:
        results = model.predict(
            source=image,
            imgsz=640,
            conf=0.65,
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
        for coords, confidence, class_id in zip(
            coordinates, confidences, class_ids
        ):
            class_id = int(class_id)
            x1, y1, x2, y2 = (float(value) for value in coords)
            box_width = max(0.0, x2 - x1)
            box_height = max(0.0, y2 - y1)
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
            mask = _sam2_mask(image, detection["box"])
            length_pixels, width_pixels = _pca_dimensions(mask)
            detection["measurement_method"] = "sam2_pca"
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

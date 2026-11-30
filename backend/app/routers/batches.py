import json
from datetime import datetime, timezone
from io import BytesIO
from pathlib import Path
from uuid import uuid4

from fastapi import APIRouter, Body, Depends, HTTPException, Query, Request, Response, status
from fastapi.responses import FileResponse
from PIL import Image, ImageOps, UnidentifiedImageError
from pydantic import BaseModel, Field
from sqlalchemy import delete
from sqlmodel import Session, select

from app.database.connection import get_session
from app.models.account_security import AuditEvent
from app.models.batch import Batch, FishImage, MeasurementResult, SizeCategory
from app.models.user import User
from app.routers.inference import ALLOWED_REFERENCE_LENGTHS_CM, MAX_IMAGE_BYTES, analyze_image, _size_category
from app.routers.profile import current_user

router = APIRouter(prefix="/batches", tags=["Batches"])
BACKEND_ROOT = Path(__file__).resolve().parents[2]
UPLOAD_ROOT = BACKEND_ROOT / "uploads" / "batches"


class BatchCreate(BaseModel):
    name: str = Field(default="", max_length=160)


class BatchMove(BaseModel):
    target_batch_id: int


def _saved_detection(result: MeasurementResult):
    detection = json.loads(result.detection_json or "{}")
    if isinstance(detection, dict) and str(detection.get("size_category")).strip().lower() in {"need review", "needs review"}:
        length = detection.get("length_mm") or result.estimated_length_mm
        if length is None:
            length_cm = detection.get("length_cm") or result.estimated_length_cm
            if length_cm is not None:
                length = length_cm * 10
        detection["size_category"] = _size_category(length) if length is not None else None
    return detection


def _owned_batch(batch_id: int, user: User, session: Session) -> Batch:
    batch = session.exec(
        select(Batch).where(Batch.id == batch_id, Batch.user_id == user.id)
    ).first()
    if batch is None:
        raise HTTPException(status_code=404, detail="Batch not found.")
    return batch


def _batch_payload(batch: Batch, session: Session) -> dict:
    images = session.exec(
        select(FishImage).where(FishImage.batch_id == batch.id)
    ).all()
    detections_count = 0
    confidences: list[float] = []
    category_counts: dict[str, int] = {}
    for image in images:
        results = session.exec(
            select(MeasurementResult).where(
                MeasurementResult.fish_image_id == image.id,
                MeasurementResult.is_current == True,  # noqa: E712
            )
        ).all()
        detections_count += sum(
            1 for result in results
            if result.processing_status in {"detected", "needs_calibration", "measured", "measured_pixels"}
        )
        for result in results:
            try:
                detection = _saved_detection(result)
            except (TypeError, json.JSONDecodeError):
                continue
            if not isinstance(detection, dict):
                continue
            confidence = detection.get("confidence")
            if isinstance(confidence, (int, float)):
                confidences.append(float(confidence))
            category = detection.get("size_category")
            if category in {"Small", "Medium", "Large"}:
                category_counts[category] = category_counts.get(category, 0) + 1
    category_order = {"Small": 0, "Medium": 1, "Large": 2}
    average_size_category = max(
        category_counts,
        key=lambda name: (category_counts[name], -category_order[name]),
        default=None,
    )
    return {
        "id": batch.id,
        "name": batch.name,
        "status": batch.status,
        "profile_picture_url": batch.profile_picture_url,
        "created_at": batch.created_at,
        "completed_at": batch.completed_at,
        "image_count": len(images),
        "detections_count": detections_count,
        "average_confidence": sum(confidences) / len(confidences) if confidences else None,
        "average_size_category": average_size_category,
        "size_category_counts": category_counts,
    }


@router.get("")
def list_batches(
    response: Response,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    response.headers["Cache-Control"] = "private, no-store"
    batches = session.exec(
        select(Batch)
        .where(Batch.user_id == user.id)
        .order_by(Batch.created_at.desc())
    ).all()
    return [_batch_payload(batch, session) for batch in batches]


@router.get("/results")
def list_result_history(
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    """Return saved image-level measurements across the current user's batches."""
    rows = session.exec(
        select(FishImage, Batch)
        .join(Batch, FishImage.batch_id == Batch.id)
        .where(Batch.user_id == user.id)
        .order_by(FishImage.uploaded_at.desc())
    ).all()
    history = []
    for image, batch in rows:
        measurements = session.exec(
            select(MeasurementResult).where(
                MeasurementResult.fish_image_id == image.id,
                MeasurementResult.is_current == True,  # noqa: E712
            ).order_by(MeasurementResult.detection_index)
        ).all()
        detections = []
        for measurement in measurements:
            try:
                value = _saved_detection(measurement)
            except (TypeError, json.JSONDecodeError):
                continue
            if isinstance(value, dict) and measurement.processing_status in {
                "detected", "needs_calibration", "measured", "measured_pixels"
            }:
                detections.append(value)
        confidences = [
            float(item["confidence"])
            for item in detections
            if isinstance(item.get("confidence"), (int, float))
        ]
        lengths = [item["length_cm"] for item in detections if isinstance(item.get("length_cm"), (int, float))]
        widths = [item["width_cm"] for item in detections if isinstance(item.get("width_cm"), (int, float))]
        categories: dict[str, int] = {}
        for item in detections:
            category = item.get("size_category")
            if category in {"Small", "Medium", "Large"}:
                categories[category] = categories.get(category, 0) + 1
        common_category = max(categories, key=categories.get, default=None)
        history.append({
            "id": image.id,
            "batch_id": batch.id,
            "batch_name": batch.name,
            "batch_status": batch.status,
            "uploaded_at": image.uploaded_at,
            "detection_count": len(detections),
            "confidence": sum(confidences) / len(confidences) if confidences else None,
            "length_cm": sum(lengths) / len(lengths) if lengths else None,
            "width_cm": sum(widths) / len(widths) if widths else None,
            "size_category": common_category,
        })
    return history


@router.get("/history")
def list_batch_history(
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    events = session.exec(
        select(AuditEvent)
        .where(
            AuditEvent.user_id == user.id,
            AuditEvent.hidden_from_history == False,
            AuditEvent.event_type.in_(
                (
                    "batch_created", "batch_deleted", "batch_completed", "batch_reopened", "image_saved",
                    "image_deleted", "image_moved", "fish_removed_from_batch",
                    "username_changed", "password_reset", "password_changed",
                )
            ),
        )
        .order_by(AuditEvent.created_at.desc())
    ).all()
    return [
        {
            "id": event.id,
            "event_type": event.event_type,
            "details": event.details,
            "batch_id": event.batch_id,
            "created_at": event.created_at,
        }
        for event in events
    ]


class HistorySelection(BaseModel):
    ids: list[int]


@router.post("/history/remove")
def remove_history(data: HistorySelection, user: User = Depends(current_user), session: Session = Depends(get_session)):
    from sqlalchemy import update
    session.exec(update(AuditEvent).where(
        AuditEvent.user_id == user.id, AuditEvent.id.in_(data.ids)
    ).values(hidden_from_history=True))
    session.commit()
    return {"removed": True}


@router.post("", status_code=status.HTTP_201_CREATED)
def create_batch(
    data: BatchCreate,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    batch = Batch(
        user_id=user.id,
        name=data.name.strip()
        or f"Batch {datetime.now().strftime('%b %d, %Y %I:%M %p')}",
    )
    session.add(batch)
    session.flush()
    session.add(AuditEvent(
        user_id=user.id,
        batch_id=batch.id,
        event_type="batch_created",
        details=batch.name,
    ))
    session.commit()
    session.refresh(batch)
    return _batch_payload(batch, session)


@router.get("/{batch_id}")
def get_batch(
    batch_id: int,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    batch = _owned_batch(batch_id, user, session)
    payload = _batch_payload(batch, session)
    payload["images"] = []
    images = session.exec(
        select(FishImage)
        .where(FishImage.batch_id == batch.id)
        .order_by(FishImage.uploaded_at.desc())
    ).all()
    for image in images:
        results = session.exec(
            select(MeasurementResult).where(
                MeasurementResult.fish_image_id == image.id,
                MeasurementResult.is_current == True,  # noqa: E712
            ).order_by(MeasurementResult.detection_index)
        ).all()
        detections = []
        for item in results:
            if item.processing_status not in {
                "detected", "needs_calibration", "measured", "measured_pixels"
            }:
                continue
            try:
                detection = _saved_detection(item)
            except (TypeError, json.JSONDecodeError):
                continue
            if isinstance(detection, dict):
                detection["detection_index"] = item.detection_index
                detections.append(detection)
        first_result = results[0] if results else None
        payload["images"].append(
            {
                "id": image.id,
                "uploaded_at": image.uploaded_at,
                "upload_status": image.upload_status,
                "result": {
                    "estimated_length_cm": first_result.estimated_length_cm
                    if first_result else None,
                    "estimated_width_cm": first_result.estimated_width_cm
                    if first_result else None,
                    "estimated_length_mm": first_result.estimated_length_mm
                    if first_result else None,
                    "estimated_width_mm": first_result.estimated_width_mm
                    if first_result else None,
                    "calibration_value": first_result.calibration_value
                    if first_result else None,
                    "size_category_id": first_result.size_category_id
                    if first_result else None,
                    "size_category": detections[0]["size_category"]
                    if detections and detections[0].get("size_category") and first_result
                    and detections[0]["detection_index"] == first_result.detection_index
                    else session.get(SizeCategory, first_result.size_category_id).name
                    if first_result and first_result.size_category_id is not None
                    and session.get(SizeCategory, first_result.size_category_id) is not None
                    else None,
                    "processing_status": first_result.processing_status
                    if first_result else "pending",
                    "detections": detections,
                },
            }
        )
    return payload


@router.post("/{batch_id}/images/{image_id}/move")
def move_batch_image(
    batch_id: int,
    image_id: int,
    data: BatchMove,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    source = _owned_batch(batch_id, user, session)
    target = _owned_batch(data.target_batch_id, user, session)
    if source.status == "completed" or target.status == "completed":
        raise HTTPException(status_code=409, detail="Only active batches can be changed.")
    image = session.exec(
        select(FishImage).where(
            FishImage.id == image_id,
            FishImage.batch_id == source.id,
        )
    ).first()
    if image is None:
        raise HTTPException(status_code=404, detail="Result not found in this batch.")
    source_directory = (UPLOAD_ROOT / str(user.id) / str(source.id)).resolve()
    try:
        source_path = (BACKEND_ROOT / image.image_path).resolve()
        source_path.relative_to(source_directory)
    except (ValueError, OSError):
        raise HTTPException(status_code=404, detail="Result image file not found.") from None
    if not source_path.is_file():
        raise HTTPException(status_code=404, detail="Result image file not found.")
    target_directory = UPLOAD_ROOT / str(user.id) / str(target.id)
    target_directory.mkdir(parents=True, exist_ok=True)
    target_path = target_directory / f"{uuid4().hex}{source_path.suffix.lower()}"
    try:
        source_path.rename(target_path)
    except OSError as exc:
        raise HTTPException(status_code=500, detail="Could not move the result image.") from exc
    image.image_path = str(target_path.relative_to(BACKEND_ROOT))
    image.batch_id = target.id
    session.add(image)
    session.add(AuditEvent(
        user_id=user.id,
        batch_id=target.id,
        event_type="image_moved",
        details=json.dumps({"image_id": image.id, "from": source.name, "to": target.name}),
    ))
    session.commit()
    try:
        source_directory.rmdir()
        source_directory.parent.rmdir()
    except OSError:
        pass
    return {"moved": True, "image_id": image.id, "batch_id": target.id, "batch_name": target.name}


@router.delete("/{batch_id}/images/{image_id}")
def delete_batch_image(
    batch_id: int,
    image_id: int,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    batch = _owned_batch(batch_id, user, session)
    if batch.status == "completed":
        raise HTTPException(status_code=409, detail="Completed batch results can only be deleted with the batch.")
    image = session.exec(
        select(FishImage).where(FishImage.id == image_id, FishImage.batch_id == batch.id)
    ).first()
    if image is None:
        raise HTTPException(status_code=404, detail="Result not found in this batch.")
    allowed_directory = (UPLOAD_ROOT / str(user.id) / str(batch.id)).resolve()
    try:
        image_path = (BACKEND_ROOT / image.image_path).resolve()
        image_path.relative_to(allowed_directory)
    except (ValueError, OSError):
        image_path = None
    # Execute this delete before scheduling the parent image delete. The
    # database FK is restrictive, so ORM delete ordering alone may try to
    # remove fish_images first and raise a foreign-key violation.
    session.exec(
        delete(MeasurementResult).where(MeasurementResult.fish_image_id == image.id)
    )
    session.delete(image)
    session.add(AuditEvent(
        user_id=user.id,
        batch_id=batch.id,
        event_type="image_deleted",
        details=json.dumps({"image_id": image_id, "batch_name": batch.name}),
    ))
    session.commit()
    if image_path is not None:
        try:
            image_path.unlink(missing_ok=True)
        except OSError:
            pass
    return {"deleted": True, "image_id": image_id}


@router.delete("/{batch_id}/images/{image_id}/fish/{detection_index}")
def delete_batch_fish(
    batch_id: int,
    image_id: int,
    detection_index: int,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    batch = _owned_batch(batch_id, user, session)
    if batch.status == "completed":
        raise HTTPException(status_code=409, detail="Completed batch results cannot be changed.")
    image = session.exec(
        select(FishImage).where(
            FishImage.id == image_id,
            FishImage.batch_id == batch.id,
        )
    ).first()
    if image is None:
        raise HTTPException(status_code=404, detail="Image not found in this batch.")
    result = session.exec(
        select(MeasurementResult).where(
            MeasurementResult.fish_image_id == image.id,
            MeasurementResult.detection_index == detection_index,
            MeasurementResult.is_current == True,  # noqa: E712
        )
    ).first()
    if result is None:
        raise HTTPException(status_code=404, detail="Fish measurement not found.")

    session.exec(
        delete(MeasurementResult).where(MeasurementResult.id == result.id)
    )
    session.add(AuditEvent(
        user_id=user.id,
        batch_id=batch.id,
        event_type="fish_removed_from_batch",
        details=json.dumps({
            "image_id": image.id,
            "detection_index": detection_index,
            "batch_name": batch.name,
        }),
    ))
    session.commit()
    remaining = session.exec(
        select(MeasurementResult).where(
            MeasurementResult.fish_image_id == image.id,
            MeasurementResult.is_current == True,  # noqa: E712
            MeasurementResult.processing_status.in_(
                ("detected", "needs_calibration", "measured", "measured_pixels")
            ),
        )
    ).all()
    return {
        "deleted": True,
        "image_id": image.id,
        "detection_index": detection_index,
        "remaining_fish": len(remaining),
    }


@router.get("/{batch_id}/images/{image_id}/content")
def get_batch_image_content(
    batch_id: int,
    image_id: int,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    _owned_batch(batch_id, user, session)
    image = session.exec(
        select(FishImage).where(
            FishImage.id == image_id,
            FishImage.batch_id == batch_id,
        )
    ).first()
    if image is None:
        raise HTTPException(status_code=404, detail="Image not found in this batch.")
    allowed_directory = (UPLOAD_ROOT / str(user.id) / str(batch_id)).resolve()
    try:
        image_path = (BACKEND_ROOT / image.image_path).resolve()
        image_path.relative_to(allowed_directory)
    except (ValueError, OSError):
        raise HTTPException(status_code=404, detail="Image file not found.") from None
    if not image_path.is_file():
        raise HTTPException(status_code=404, detail="Image file not found.")
    return FileResponse(image_path, media_type="image/jpeg")


@router.delete("/{batch_id}")
def delete_batch(
    batch_id: int,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    """Delete an owned batch and all associated measurements and image files."""
    batch = _owned_batch(batch_id, user, session)
    images = session.exec(
        select(FishImage).where(FishImage.batch_id == batch.id)
    ).all()
    uploaded_paths: list[Path] = []
    allowed_upload_dir = (UPLOAD_ROOT / str(user.id) / str(batch.id)).resolve()

    for image in images:
        try:
            image_path = (BACKEND_ROOT / image.image_path).resolve()
            image_path.relative_to(allowed_upload_dir)
            uploaded_paths.append(image_path)
        except (ValueError, OSError):
            # Never remove a path outside this user's batch upload folder.
            pass
        session.exec(
            delete(MeasurementResult).where(
                MeasurementResult.fish_image_id == image.id
            )
        )
        session.delete(image)

    batch_name = batch.name
    # Preserve previous events in history while releasing their foreign-key
    # references so deleting this batch cannot erase or block its audit trail.
    related_events = session.exec(
        select(AuditEvent).where(AuditEvent.batch_id == batch.id)
    ).all()
    for event in related_events:
        event.batch_id = None
        session.add(event)

    session.delete(batch)
    session.add(AuditEvent(
        user_id=user.id,
        batch_id=None,
        event_type="batch_deleted",
        details=json.dumps({"batch_id": batch_id, "name": batch_name}),
    ))
    session.commit()

    for image_path in uploaded_paths:
        try:
            image_path.unlink(missing_ok=True)
        except OSError:
            # The database records are deleted; an inaccessible file can be
            # cleaned up later without preventing the batch deletion.
            pass

    try:
        allowed_upload_dir.rmdir()
        allowed_upload_dir.parent.rmdir()
    except OSError:
        pass
    return {"deleted": True, "batch_id": batch_id}


@router.post("/{batch_id}/live-frames")
@router.post("/{batch_id}/images", status_code=status.HTTP_201_CREATED)
def analyze_and_save_image(
    request: Request,
    batch_id: int,
    image_bytes: bytes = Body(..., media_type="application/octet-stream"),
    reference_length_cm: float | None = Query(default=None, gt=0, le=100),
    reference_start_x: float | None = Query(default=None, ge=0),
    reference_start_y: float | None = Query(default=None, ge=0),
    reference_end_x: float | None = Query(default=None, ge=0),
    reference_end_y: float | None = Query(default=None, ge=0),
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    batch = _owned_batch(batch_id, user, session)
    if batch.status == "completed":
        raise HTTPException(status_code=409, detail="This batch is completed.")
    if not image_bytes:
        raise HTTPException(status_code=400, detail="Choose an image first.")
    if len(image_bytes) > MAX_IMAGE_BYTES:
        raise HTTPException(
            status_code=413,
            detail="Image is too large. Choose an image under 10 MB.",
        )

    try:
        with Image.open(BytesIO(image_bytes)) as source:
            normalized = ImageOps.exif_transpose(source).convert("RGB")
            width, height = normalized.size
    except (UnidentifiedImageError, OSError, ValueError):
        raise HTTPException(
            status_code=415,
            detail="The uploaded file is not a supported image.",
        ) from None

    calibration_values = (
        reference_length_cm,
        reference_start_x,
        reference_start_y,
        reference_end_x,
        reference_end_y,
    )
    calibration = None
    if any(value is not None for value in calibration_values):
        if any(value is None for value in calibration_values):
            raise HTTPException(
                status_code=422,
                detail="Provide the reference length and both calibration points.",
            )
        calibration = {
            "reference_length_cm": reference_length_cm,
            "start": [reference_start_x, reference_start_y],
            "end": [reference_end_x, reference_end_y],
        }
        if reference_length_cm not in ALLOWED_REFERENCE_LENGTHS_CM:
            raise HTTPException(
                status_code=422,
                detail="Use the fixed 10 cm calibration segment at the same camera height as the fish.",
            )

    live = request.url.path.rstrip("/").endswith("/live-frames")
    detection = analyze_image(image_bytes, calibration, live=live)
    if live and not detection["detections"]:
        return {"saved": False, "batch_id": batch.id, "count": 0, "detections": []}
    user_dir = UPLOAD_ROOT / str(user.id) / str(batch.id)
    user_dir.mkdir(parents=True, exist_ok=True)
    image_path = user_dir / f"{uuid4().hex}.jpg"
    normalized.save(image_path, format="JPEG", quality=92, optimize=True)

    image = FishImage(
        batch_id=batch.id,
        image_path=str(image_path.relative_to(BACKEND_ROOT)),
        upload_status="processed",
        uploaded_at=datetime.now(timezone.utc),
    )
    session.add(image)
    session.flush()
    detected = detection["detections"]
    session.add(AuditEvent(
        user_id=user.id,
        batch_id=batch.id,
        event_type="image_saved",
        details=json.dumps({
            "batch_name": batch.name,
            "image_id": image.id,
            "fish_count": len(detected),
        }),
    ))
    processing_status = "no_detection" if not detected else "measured"
    if not detected:
        session.add(MeasurementResult(
            fish_image_id=image.id,
            processing_status=processing_status,
            detection_json="{}",
            model_version="active-detector",
        ))
    else:
        for index, measured in enumerate(detected):
            category_name = measured.get("size_category")
            category = None
            if category_name in {"Small", "Medium", "Large"}:
                category = session.exec(
                    select(SizeCategory).where(SizeCategory.name == category_name)
                ).first()
            session.add(MeasurementResult(
                fish_image_id=image.id,
                detection_index=index,
                estimated_length_cm=measured.get("length_cm"),
                estimated_width_cm=measured.get("width_cm"),
                calibration_value=detection["calibration"]["pixels_per_mm"],
                estimated_length_mm=measured.get("length_mm"),
                estimated_width_mm=measured.get("width_mm"),
                size_category_id=category.id if category else None,
                model_version="yolo-sam2-pca",
                processing_status=processing_status,
                detection_json=json.dumps(measured),
                is_current=True,
            ))
    session.commit()
    session.refresh(image)
    return {
        "image_id": image.id,
        "batch_id": batch.id,
        "image_width": width,
        "image_height": height,
        "count": detection["count"],
        "detections": detection["detections"],
        "calibration": detection["calibration"],
        "saved": True,
    }


@router.post("/{batch_id}/complete")
def complete_batch(
    batch_id: int,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    batch = _owned_batch(batch_id, user, session)
    if batch.status != "completed":
        batch.status = "completed"
        batch.completed_at = datetime.now(timezone.utc)
        session.add(batch)
        session.add(AuditEvent(
            user_id=user.id,
            batch_id=batch.id,
            event_type="batch_completed",
            details=batch.name,
        ))
        session.commit()
        session.refresh(batch)
    return _batch_payload(batch, session)


@router.post("/{batch_id}/reopen")
def reopen_batch(
    batch_id: int,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    batch = _owned_batch(batch_id, user, session)
    if batch.status == "completed":
        batch.status = "in_progress"
        batch.completed_at = None
        session.add(batch)
        session.add(AuditEvent(
            user_id=user.id,
            batch_id=batch.id,
            event_type="batch_reopened",
            details=json.dumps({"batch_name": batch.name}),
        ))
        session.commit()
        session.refresh(batch)
    return _batch_payload(batch, session)

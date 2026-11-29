import json
import math
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, ConfigDict
from sqlalchemy import func
from sqlmodel import Session, select

from app.models.account_security import AuditEvent
from app.database.connection import get_session
from app.models.batch import MeasurementResult
from app.models.user import User
from app.routers.profile import current_user
from app.services.account_deletion import delete_user_records, remove_uploaded_files

router = APIRouter(prefix="/admin", tags=["Admin"])


class UserRoleUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")
    role: Literal["admin", "farmer"]


def _require_admin(user: User) -> None:
    if user.role.strip().lower() != "admin":
        raise HTTPException(status_code=403, detail="Admin access is required.")


@router.get("/users")
def list_registered_users(
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    """List account directory fields for administrators only."""
    _require_admin(user)

    users = session.exec(select(User).order_by(User.created_at.desc())).all()
    measurements = session.exec(
        select(MeasurementResult).where(MeasurementResult.is_current == True)  # noqa: E712
    ).all()
    confidences: list[float] = []
    lengths: list[float] = []
    widths: list[float] = []
    for measurement in measurements:
        if measurement.processing_status not in {
            "detected", "needs_calibration", "measured", "measured_pixels"
        }:
            continue
        try:
            detection = json.loads(measurement.detection_json or "{}")
        except (TypeError, json.JSONDecodeError):
            continue
        if not isinstance(detection, dict):
            continue

        confidence = detection.get("confidence")
        length = detection.get("length_cm", measurement.estimated_length_cm)
        width = detection.get("width_cm", measurement.estimated_width_cm)
        if isinstance(confidence, (int, float)) and math.isfinite(confidence):
            confidences.append(float(confidence))
        if (
            isinstance(length, (int, float))
            and isinstance(width, (int, float))
            and math.isfinite(length)
            and math.isfinite(width)
        ):
            lengths.append(float(length))
            widths.append(float(width))

    logins = session.exec(
        select(User, AuditEvent.created_at)
        .join(AuditEvent, AuditEvent.user_id == User.id)
        .where(AuditEvent.event_type == "login_success")
        .order_by(AuditEvent.created_at.desc(), AuditEvent.id.desc())
        .limit(50)
    ).all()
    return {
        "recent_logins": [
            {"account": account.username or account.email, "created_at": timestamp}
            for account, timestamp in logins
        ],
        "count": len(users),
        "current_admin_id": user.id,
        "summary": {
            "average_confidence": (
                sum(confidences) / len(confidences) if confidences else None
            ),
            "average_length_cm": sum(lengths) / len(lengths) if lengths else None,
            "average_width_cm": sum(widths) / len(widths) if widths else None,
            "confidence_detection_count": len(confidences),
            "measured_fish_count": len(lengths),
        },
        "users": [
            {
                "id": account.id,
                "full_name": account.full_name,
                "username": account.username,
                "email": account.email,
                "role": account.role,
                "account_status": account.account_status,
                "is_verified": account.is_verified,
                "created_at": account.created_at,
            }
            for account in users
        ],
    }


@router.patch("/users/{target_user_id}/role")
def update_user_role(
    target_user_id: int,
    data: UserRoleUpdate,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    _require_admin(user)
    target = session.get(User, target_user_id)
    if target is None:
        raise HTTPException(status_code=404, detail="User not found.")
    old_role = target.role.strip().lower()
    if old_role == data.role:
        return {"updated": False, "role": old_role}
    if target.id == user.id:
        raise HTTPException(
            status_code=409,
            detail="You cannot change your own role from the Admin Panel.",
        )
    if old_role == "admin" and data.role == "farmer":
        admin_count = session.exec(
            select(func.count(User.id)).where(
                func.lower(func.trim(User.role)) == "admin"
            )
        ).one()
        if admin_count <= 1:
            raise HTTPException(
                status_code=409,
                detail="The last administrator cannot be changed to a farmer.",
            )

    target.role = data.role
    session.add(target)
    session.add(AuditEvent(
        user_id=user.id,
        event_type="admin_user_role_changed",
        details=json.dumps({
            "target_user_id": target.id,
            "old_role": old_role,
            "new_role": data.role,
        }),
    ))
    session.commit()
    return {"updated": True, "user_id": target.id, "role": target.role}


@router.delete("/users/{target_user_id}")
def delete_registered_user(
    target_user_id: int,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    _require_admin(user)
    target = session.get(User, target_user_id)
    if target is None:
        raise HTTPException(status_code=404, detail="User not found.")
    if target.id == user.id:
        raise HTTPException(
            status_code=409,
            detail="Use your Profile page to verify and delete your own account.",
        )
    if target.role.strip().lower() == "admin":
        admin_count = session.exec(
            select(func.count(User.id)).where(
                func.lower(func.trim(User.role)) == "admin"
            )
        ).one()
        if admin_count <= 1:
            raise HTTPException(
                status_code=409,
                detail="The last administrator cannot be deleted.",
            )

    target_id = target.id
    target_email = target.email
    uploaded_paths = delete_user_records(session, target)
    session.add(AuditEvent(
        user_id=user.id,
        event_type="admin_user_deleted",
        details=json.dumps({"target_user_id": target_id, "email": target_email}),
    ))
    session.commit()
    remove_uploaded_files(uploaded_paths)
    return {"deleted": True, "user_id": target_id}

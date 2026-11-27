from pathlib import Path

from sqlalchemy import delete, update
from sqlmodel import Session, select

from app.models.account_security import AuditEvent, EmailVerification, UserSession
from app.models.batch import Batch, FishImage, MeasurementResult
from app.models.email_otp import EmailOTP
from app.models.farm import FarmMembership
from app.models.farmer_profile import FarmerProfile
from app.models.password_reset import PasswordReset
from app.models.pending_registration import PendingRegistration
from app.models.user import User

BACKEND_ROOT = Path(__file__).resolve().parents[2]
UPLOAD_ROOT = BACKEND_ROOT / "uploads" / "batches"


def delete_user_records(session: Session, user: User) -> list[Path]:
    """Delete a user's account data and return their safe upload paths."""
    user_id = user.id
    if user_id is None:
        return []

    batches = session.exec(select(Batch).where(Batch.user_id == user_id)).all()
    batch_ids = [batch.id for batch in batches if batch.id is not None]
    images = (
        session.exec(select(FishImage).where(FishImage.batch_id.in_(batch_ids))).all()
        if batch_ids
        else []
    )

    uploaded_paths: list[Path] = []
    for image in images:
        allowed_directory = (UPLOAD_ROOT / str(user_id) / str(image.batch_id)).resolve()
        try:
            image_path = (BACKEND_ROOT / image.image_path).resolve()
            image_path.relative_to(allowed_directory)
            uploaded_paths.append(image_path)
        except (ValueError, OSError):
            # Do not unlink paths outside this account's batch upload folder.
            continue

    if images:
        image_ids = [image.id for image in images if image.id is not None]
        if image_ids:
            session.exec(
                delete(MeasurementResult).where(
                    MeasurementResult.fish_image_id.in_(image_ids)
                )
            )
        session.exec(delete(FishImage).where(FishImage.batch_id.in_(batch_ids)))

    if batch_ids:
        # Audit events survive batch deletion without retaining the batch FK.
        session.exec(
            update(AuditEvent)
            .where(AuditEvent.batch_id.in_(batch_ids))
            .values(batch_id=None)
        )
        session.exec(delete(Batch).where(Batch.id.in_(batch_ids)))

    session.exec(delete(FarmMembership).where(FarmMembership.user_id == user_id))
    session.exec(delete(FarmerProfile).where(FarmerProfile.user_id == user_id))
    session.exec(delete(EmailVerification).where(EmailVerification.user_id == user_id))
    session.exec(delete(UserSession).where(UserSession.user_id == user_id))
    session.exec(delete(AuditEvent).where(AuditEvent.user_id == user_id))
    session.exec(delete(EmailOTP).where(EmailOTP.email == user.email))
    session.exec(delete(PasswordReset).where(PasswordReset.email == user.email))
    session.exec(delete(PendingRegistration).where(PendingRegistration.email == user.email))
    session.delete(user)
    return uploaded_paths


def remove_uploaded_files(paths: list[Path]) -> None:
    for path in paths:
        try:
            path.unlink(missing_ok=True)
        except OSError:
            # Database deletion is already committed; inaccessible files can
            # be cleaned up later without restoring a deleted account.
            pass

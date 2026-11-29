import base64
from io import BytesIO
from PIL import Image, ImageOps
import json

import jwt
from fastapi import APIRouter, Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import func
from sqlmodel import Session, select

from app.database.connection import get_session
from app.models.account_security import AuditEvent
from app.models.farmer_profile import FarmerProfile
from app.models.user import User
from app.routers import auth
from app.services.account_deletion import delete_user_records, remove_uploaded_files

router = APIRouter(prefix="/profile", tags=["Profile"])
bearer = HTTPBearer(auto_error=False)


def current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
    session: Session = Depends(get_session),
) -> User:
    if credentials is None:
        raise HTTPException(401, "Please log in again.")
    if not auth.JWT_SECRET_KEY:
        raise HTTPException(503, "Authentication is not configured.")
    try:
        payload = jwt.decode(
            credentials.credentials, auth.JWT_SECRET_KEY,
            algorithms=[auth.JWT_ALGORITHM],
            options={"require": ["sub", "iat", "exp"]},
        )
        if payload.get("purpose") is not None:
            raise ValueError("Not an access token")
        user_id = int(payload["sub"])
    except (jwt.InvalidTokenError, ValueError, TypeError, KeyError):
        raise HTTPException(401, "Your session has expired. Please log in again.")
    user = session.get(User, user_id)
    if user is None or not user.is_verified:
        raise HTTPException(401, "Please log in again.")
    return user


class ProfileUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")
    full_name: str | None = Field(default=None, min_length=1, max_length=120)
    username: str | None = Field(default=None, max_length=80)
    farm_name: str = Field(default="", max_length=160)
    farm_location: str = Field(default="", max_length=240)

    @field_validator("full_name", "username", "farm_name", "farm_location", mode="before")
    @classmethod
    def strip_text(cls, value):
        return value.strip() if isinstance(value, str) else value


class PasswordUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")
    current_password: str = Field(min_length=1, max_length=256)
    new_password: str = Field(min_length=8, max_length=256)


class AccountDeleteRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    current_password: str = Field(min_length=1, max_length=256)


def profile_data(user: User, profile: FarmerProfile | None):
    return {
        "id": user.id, "full_name": user.full_name, "email": user.email,
        "username": user.username, "avatar_image": user.avatar_image,
        "role": user.role,
        "farm_name": profile.farm_name if profile else "",
        "farm_location": profile.farm_location if profile else "",
    }


class ProfilePhoto(BaseModel):
    image: str = Field(max_length=13981016)


@router.put("/photo")
def save_photo(data: ProfilePhoto, user: User = Depends(current_user), session: Session = Depends(get_session)):
    try:
        with Image.open(BytesIO(base64.b64decode(data.image, validate=True))) as source:
            if source.width * source.height > 40000000:
                raise ValueError("Image too large")
            photo = ImageOps.fit(ImageOps.exif_transpose(source).convert("RGB"), (192, 192))
            output = BytesIO()
            photo.save(output, format="JPEG", quality=85)
    except (OSError, ValueError, Image.DecompressionBombError):
        raise HTTPException(422, "Choose a readable profile photo.") from None
    user.avatar_image = base64.b64encode(output.getvalue()).decode("ascii")
    session.add(user)
    session.commit()
    return profile_data(user, session.get(FarmerProfile, user.id))


@router.get("")
def get_profile(user: User = Depends(current_user), session: Session = Depends(get_session)):
    return profile_data(user, session.get(FarmerProfile, user.id))


@router.put("")
def update_profile(data: ProfileUpdate, user: User = Depends(current_user),
                   session: Session = Depends(get_session)):
    # Serialize concurrent updates and the initial profile-row insert.
    user = session.exec(select(User).where(User.id == user.id).with_for_update()).one()
    changed_username = None
    username = (data.username or "").strip()
    if username:
        if len(username) < 3:
            raise HTTPException(422, "Username must contain at least 3 characters.")
        if any(character.isspace() for character in username):
            raise HTTPException(422, "Username cannot contain spaces.")
        duplicate = session.exec(
            select(User).where(
                func.lower(User.username) == username.lower(),
                User.id != user.id,
            )
        ).first()
        if duplicate is not None:
            raise HTTPException(409, "That username is already in use.")
        if username != user.username:
            changed_username = {"old": user.username, "new": username}
            user.username = username
    profile = session.get(FarmerProfile, user.id)
    if profile is None:
        profile = FarmerProfile(user_id=user.id)
    if data.full_name is not None:
        user.full_name = data.full_name
    profile.farm_name = data.farm_name
    profile.farm_location = data.farm_location
    session.add(user)
    session.add(profile)
    if changed_username is not None:
        session.add(AuditEvent(
            user_id=user.id,
            event_type="username_changed",
            details=json.dumps(changed_username),
        ))
    session.commit()
    session.refresh(user)
    session.refresh(profile)
    return profile_data(user, profile)


@router.post("/password")
def change_password(data: PasswordUpdate, user: User = Depends(current_user),
                    session: Session = Depends(get_session)):
    user = session.exec(select(User).where(User.id == user.id).with_for_update()).one()
    if not auth.password_hasher.verify(data.current_password, user.password_hash):
        raise HTTPException(400, "Current password is incorrect.")
    if data.new_password == data.current_password:
        raise HTTPException(422, "Choose a different new password.")
    if not data.new_password.strip():
        raise HTTPException(422, "The new password cannot contain only spaces.")
    user.password_hash = auth.password_hasher.hash(data.new_password)
    session.add(user)
    session.add(AuditEvent(
        user_id=user.id,
        event_type="password_changed",
        details="Password changed from the profile settings.",
    ))
    session.commit()
    return {"message": "Password updated successfully."}


@router.delete("/account")
def delete_own_account(
    data: AccountDeleteRequest,
    user: User = Depends(current_user),
    session: Session = Depends(get_session),
):
    user = session.exec(
        select(User).where(User.id == user.id).with_for_update()
    ).one()
    if not auth.password_hasher.verify(data.current_password, user.password_hash):
        raise HTTPException(status_code=400, detail="Current password is incorrect.")
    if user.role.strip().lower() == "admin":
        admin_count = session.exec(
            select(func.count(User.id)).where(
                func.lower(func.trim(User.role)) == "admin"
            )
        ).one()
        if admin_count <= 1:
            raise HTTPException(
                status_code=409,
                detail="The last administrator cannot delete their own account.",
            )

    uploaded_paths = delete_user_records(session, user)
    session.add(AuditEvent(
        user_id=None,
        event_type="account_deleted",
        details="Self-service account deletion completed.",
    ))
    session.commit()
    remove_uploaded_files(uploaded_paths)
    return {"deleted": True}

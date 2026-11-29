
from sqlmodel import SQLModel, Field
from datetime import datetime, timezone


def utc_now():
    return datetime.now(timezone.utc)


class User(SQLModel, table=True):
    __tablename__ = "users"

    # Unique user ID
    id: int | None = Field(default=None, primary_key=True)

    # Account information
    full_name: str
    username: str = Field(default="", max_length=80, index=True)
    email: str = Field(unique=True, index=True)
    password_hash: str
    avatar_image: str | None = None
    profile_picture_url: str | None = Field(default=None, max_length=500)
    account_status: str = Field(default="active", max_length=24)
    created_at: datetime = Field(default_factory=utc_now)

    # Email verification
    is_verified: bool = Field(default=False)

    # OTP verification information
    otp_hash: str | None = Field(default=None)
    otp_expires_at: int | None = Field(default=None)
    resend_available_at: int | None = Field(default=None)
    otp_attempts: int = Field(default=0)

    # User role, default is "farmer"
    role: str = Field(default="farmer", max_length=20)

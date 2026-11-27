from datetime import datetime, timezone

from sqlmodel import Field, SQLModel


def utc_now():
    return datetime.now(timezone.utc)


class Farm(SQLModel, table=True):
    __tablename__ = "farms"

    id: int | None = Field(default=None, primary_key=True)
    name: str = Field(max_length=160, index=True)
    location: str = Field(default="", max_length=240)
    created_at: datetime = Field(default_factory=utc_now)


class FarmMembership(SQLModel, table=True):
    __tablename__ = "farm_memberships"

    id: int | None = Field(default=None, primary_key=True)
    user_id: int = Field(foreign_key="users.id", index=True)
    farm_id: int = Field(foreign_key="farms.id", index=True)
    farm_role: str = Field(default="owner", max_length=24)
    joined_at: datetime = Field(default_factory=utc_now)

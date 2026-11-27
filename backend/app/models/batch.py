from datetime import datetime, timezone

from sqlmodel import Field, SQLModel


def utc_now():
    return datetime.now(timezone.utc)


class Batch(SQLModel, table=True):
    __tablename__ = "batches"

    id: int | None = Field(default=None, primary_key=True)
    user_id: int = Field(foreign_key="users.id", index=True)
    farm_id: int | None = Field(default=None, foreign_key="farms.id", index=True)
    name: str = Field(default="", max_length=160)
    profile_picture_url: str | None = Field(default=None, max_length=500)
    status: str = Field(default="in_progress", max_length=24, index=True)
    created_at: datetime = Field(default_factory=utc_now)
    completed_at: datetime | None = None


class FishImage(SQLModel, table=True):
    __tablename__ = "fish_images"

    id: int | None = Field(default=None, primary_key=True)
    batch_id: int = Field(foreign_key="batches.id", index=True)
    image_path: str = Field(max_length=500)
    upload_status: str = Field(default="uploaded", max_length=24)
    captured_at: datetime | None = None
    uploaded_at: datetime = Field(default_factory=utc_now)


class MeasurementResult(SQLModel, table=True):
    __tablename__ = "measurement_results"

    id: int | None = Field(default=None, primary_key=True)
    fish_image_id: int = Field(foreign_key="fish_images.id", index=True)
    detection_index: int = Field(default=0)
    size_category_id: int | None = Field(default=None, foreign_key="size_categories.id")
    estimated_length_cm: float | None = None
    estimated_width_cm: float | None = None
    estimated_length_mm: float | None = None
    estimated_width_mm: float | None = None
    calibration_value: float | None = None
    model_version: str | None = Field(default=None, max_length=80)
    processing_status: str = Field(default="pending", max_length=24)
    detection_json: str = Field(default="[]")
    is_current: bool = Field(default=True)
    created_at: datetime = Field(default_factory=utc_now)


class SizeCategory(SQLModel, table=True):
    __tablename__ = "size_categories"

    id: int | None = Field(default=None, primary_key=True)
    name: str = Field(max_length=80, unique=True, index=True)
    min_length_cm: float
    max_length_cm: float | None = None
    is_active: bool = Field(default=True)

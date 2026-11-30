from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import text
from sqlmodel import Session, SQLModel, select

from app.models.user import User
from app.models.password_reset import PasswordReset
from app.models.email_otp import EmailOTP
from app.models.pending_registration import PendingRegistration
from app.models.farmer_profile import FarmerProfile
from app.models import (
    AuditEvent,
    Batch,
    EmailVerification,
    Farm,
    FarmMembership,
    FishImage,
    MeasurementResult,
    SizeCategory,
    UserSession,
)
from app.routers import admin, auth, batches, inference, profile
from app.database.connection import engine




# Create database tables when FastAPI starts.
@asynccontextmanager
async def lifespan(app: FastAPI):
    SQLModel.metadata.create_all(engine)
    # create_all creates missing tables but does not add columns to tables
    # that already exist. Keep this small migration idempotent for existing
    # PostgreSQL installations.
    with engine.begin() as connection:
        connection.execute(text("ALTER TABLE users ADD COLUMN IF NOT EXISTS avatar_image TEXT"))
        connection.execute(text("ALTER TABLE audit_events ADD COLUMN IF NOT EXISTS hidden_from_history BOOLEAN NOT NULL DEFAULT FALSE"))
        connection.execute(text(
            "ALTER TABLE users ADD COLUMN IF NOT EXISTS username VARCHAR(80) NOT NULL DEFAULT ''"
        ))
        connection.execute(text(
            "ALTER TABLE users ADD COLUMN IF NOT EXISTS profile_picture_url VARCHAR(500)"
        ))
        connection.execute(text(
            "ALTER TABLE users ADD COLUMN IF NOT EXISTS account_status VARCHAR(24) NOT NULL DEFAULT 'active'"
        ))
        connection.execute(text(
            "ALTER TABLE users ADD COLUMN IF NOT EXISTS created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP"
        ))
        connection.execute(text(
            "ALTER TABLE measurement_results ADD COLUMN IF NOT EXISTS detection_json TEXT NOT NULL DEFAULT '[]'"
        ))
        connection.execute(text(
            "ALTER TABLE measurement_results ADD COLUMN IF NOT EXISTS estimated_width_cm DOUBLE PRECISION"
        ))
        connection.execute(text(
            "ALTER TABLE measurement_results ADD COLUMN IF NOT EXISTS estimated_length_mm DOUBLE PRECISION"
        ))
        connection.execute(text(
            "ALTER TABLE measurement_results ADD COLUMN IF NOT EXISTS estimated_width_mm DOUBLE PRECISION"
        ))
        connection.execute(text(
            "ALTER TABLE measurement_results ADD COLUMN IF NOT EXISTS detection_index INTEGER NOT NULL DEFAULT 0"
        ))
    with Session(engine) as session:
        # Lower limits are inclusive and upper limits are exclusive.
        default_categories = [
            ("Small", 0.0, 20.0),
            ("Medium", 20.0, 29.0),
            ("Large", 29.0, None),
        ]
        for name, minimum, maximum in default_categories:
            category = session.exec(
                select(SizeCategory).where(SizeCategory.name == name)
            ).first()
            if category is None:
                session.add(
                    SizeCategory(
                        name=name,
                        min_length_cm=minimum,
                        max_length_cm=maximum,
                    )
                )
            else:
                category.min_length_cm = minimum
                category.max_length_cm = maximum
        session.commit()
    yield


app = FastAPI(
    title="TilapiaSize API",
    description="Backend API for TilapiaSize",
    version="1.0.0",
    lifespan=lifespan,
)


# Allow Flutter Web to connect during development.
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r"http://(localhost|127\.0\.0\.1):\d+",
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Register authentication routes.
app.include_router(auth.router)
app.include_router(profile.router)
app.include_router(admin.router)
app.include_router(inference.router)
app.include_router(batches.router)


@app.get("/")
def home():
    return {
        "message": "Welcome to TilapiaSize API",
        "status": "running",
    }

@app.get("/health")
def health_check():
    return {
        "status": "healthy",
    }

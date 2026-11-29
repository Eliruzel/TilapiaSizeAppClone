from pathlib import Path

from ultralytics import YOLO

BACKEND_ROOT = Path(__file__).resolve().parents[1]
RUN_DIR = BACKEND_ROOT / "runs" / "detect" / "training" / "tilapia_hard_negatives"

def main():
    # Choose the dataset
    DATASET_CONFIG = BACKEND_ROOT / "datasets" / "local_dataset" / "data.yaml"

    resume_checkpoint = RUN_DIR / "weights" / "last.pt"
    if resume_checkpoint.is_file():
        model = YOLO(str(resume_checkpoint))
        model.train(resume=True)
        return

    # Load YOLOv8 Nano
    starting_weights = (
        BACKEND_ROOT
        / "runs"
        / "detect"
        / "runs"
        / "detect"
        / "local_tilapia"
        / "weights"
        / "best.pt"
    )
    model = YOLO(str(starting_weights))

    # Train the model
    model.train(
        data=str(DATASET_CONFIG),
        epochs=50,
        imgsz=640,
        batch=8,
        device=0,
        workers=0,
        project=str(RUN_DIR.parent),
        name="tilapia_hard_negatives",
    )

if __name__ == "__main__":
    main()

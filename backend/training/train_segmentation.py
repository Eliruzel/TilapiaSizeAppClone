from argparse import ArgumentParser
from pathlib import Path

from ultralytics import YOLO

BACKEND_ROOT = Path(__file__).resolve().parents[1]
DATASET = BACKEND_ROOT / "datasets" / "instance_segmentation_dataset" / "data.yaml"

def main():
    parser = ArgumentParser(description="Train the TilapiaSize instance segmentation model.")
    parser.add_argument("--device", default="0", help="GPU index or cpu (default: 0)")
    args = parser.parse_args()

    if not DATASET.is_file():
        parser.error(f"Dataset configuration missing: {DATASET}")

    model = YOLO(str(BACKEND_ROOT / "models/pretrained/yolov8n-seg.pt"))
    model.train(
        data=str(DATASET),
        epochs=30,
        imgsz=640,
        batch=8,
        device=args.device,
        workers=0,
        project=str(BACKEND_ROOT / "runs" / "segment"),
        name="tilapia_seg_v1",
    )


if __name__ == "__main__":
    main()

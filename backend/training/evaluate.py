from pathlib import Path

from ultralytics import YOLO

BACKEND_ROOT = Path(__file__).resolve().parents[1]

def main():

    # ==================================
    # 1. EVALUATE ONLINE DATASET MODEL
    # ==================================

    print("\n========== ONLINE DATASET ==========")

    online_model = YOLO(
        str(BACKEND_ROOT / "runs/detect/runs/detect/online_tilapia-3/weights/best.pt")
    )

    online_results = online_model.val(
        data=str(BACKEND_ROOT / "datasets/online_dataset/data.yaml"),
        split="test",
        device=0
    )

    print("\nONLINE RESULTS:")
    for metric, value in online_results.results_dict.items():
        print(f"{metric}: {value}")


    # ==================================
    # 2. EVALUATE LOCAL DATASET MODEL
    # ==================================

    print("\n========== LOCAL DATASET ==========")

    local_model = YOLO(str(
        BACKEND_ROOT
        / "runs"
        / "detect"
        / "training"
        / "tilapia_hard_negatives"
        / "weights"
        / "last.pt"
    ))

    local_results = local_model.val(
        data=str(BACKEND_ROOT / "datasets" / "local_dataset" / "data.yaml"),
        split="test",
        device=0
    )

    print("\nLOCAL RESULTS:")
    for metric, value in local_results.results_dict.items():
        print(f"{metric}: {value}")


if __name__ == "__main__":
    main()

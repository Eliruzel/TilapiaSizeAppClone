# TilapiaSize conversation notes

November 28–29, 2026. This is a summary of the project discussion and reported results, rather than a verbatim transcript.

## How inspection works

The web backend uses a YOLOv8 detector to find tilapia, matches each detection to a distinct YOLO segmentation outline, and uses PCA to estimate the outline's length and width in pixels. Width includes fins covered by the mask. The backend converts the pixel spans to centimeters using the camera scale. The CSV files are reports from earlier runs; the app processes each new upload.

SAM2 was discussed as a possible additional segmentation stage. The implemented web measurement path uses the trained YOLO mask directly. The configured segmentation checkpoint is `tilapia_seg_v1-2/weights/best.pt` from the 30-epoch run. A 50-epoch run also exists. Both runs recorded the same dataset configuration path, which does not establish which size groups were present at training time.

Grades are **Small** through 20 cm, **Medium** above 20 cm through 28 cm, and **Large** above 28 cm. A failed detection has no size grade.

## Camera calibration and results

The chosen camera height is **30 cm**, measured from the lens to the surface holding the fish. A 50 cm setup was discussed but not adopted. Each scale assumes the lens, zoom, crop, and framing used for its ruler photos.

| Photo dimensions | Calibration | Result reported in the conversation |
| --- | --- | --- |
| 432 × 432 | About 114 pixels across 10 cm, or 1.14 px/mm | Four ruler-photo estimates were 22.65, 23.17, 23.75, and 21.41 cm. They were within about 0.5 cm of readings estimated from those same photos. |
| 2976 × 3968 portrait | About 9.8 px/mm, estimated from ruler marks in five photos | The previous default of about 3.78 px/mm overstated lengths. With the corrected scale, six measured fish appearances were 22.34–22.59 cm, all Medium. |

The backend selects the fixed setup by image dimensions; it cannot verify physical camera height from those dimensions. To validate accuracy independently, compare new predictions with hand-measured snout-to-tail lengths.

The earlier 234-photo segmentation test produced **231 measurements**. After the category gaps were removed, the totals were **44 Small, 149 Medium, and 38 Large**. Three photos had no usable mask.

## The 20 new photos and the open question

The photos in `backend/datasets/test_segmentation_camera_height/` were kept separate for testing. They were not used for retraining. Predicting on photos requires no label files. Scoring segmentation masks against ground truth or training on them requires polygon labels for each fish.

The latest run measured fish in **6 of 20 photos**. The other **14 returned no detection**. The local per-photo report is `backend/datasets/test_segmentation_camera_height/inspection_results.csv`. The new scale corrected the centimeter conversion; it did not recover missed fish.

At the point this conversation was saved, the cause of the 14 misses had **not** been established. The next diagnostic is to compare detector boxes and scores on successful and missed photos, then inspect segmentation masks and box overlap. Current thresholds observed in the code were 0.35 for detection, 0.25 for segmentation, and 0.30 overlap for matching. CPU inference and running two models were discussed as possible contributors to latency; no stage timing was established.

## Web app decisions

- Size Inspection and Inspection Result appear as two blocks on wide screens and stack on phones. The result initially shows only its header. A rejected upload shows a warning above the upload area.
- Numbered boxes link each fish in the preview to its category, length, outline width, and detection confidence. Confidence describes fish identification, not measurement accuracy.
- Browsing and dropping a photo share the inspection flow. Canceling the browser picker should release the loading state.
- Save to batch supports selecting an active batch or creating one. My Batches shows the name, creation date, and tilapia count. History supports selecting entries for removal from the visible list.
- The header shows the username and profile photo or initial. Account details shows username, farm name, and farm location. A successful password change signs the user out.

## Repository and release notes

Training scripts were grouped under `backend/training/`, pretrained weights under `backend/models/pretrained/`, and documentation under `docs/`. Dataset contents, model weights, uploads, the Python environment, and the real environment file are intended to stay local. Dataset configuration and the credential-free environment template can be shared.

The old `backend/.env` was removed from the GitHub main branch's history while preserving the local file. The credentials identified for rotation were `DB_PASSWORD`, `SMTP_APP_PASSWORD`, and `JWT_SECRET_KEY`. Rotation was not confirmed. No credential values are included here.

The user requested a reminder when changes are ready to push. The portrait calibration should be checked against a physical measurement before release. Several dashboard changes were reported as implemented without a browser preview.

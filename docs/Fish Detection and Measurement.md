### C. Fish Detection and Measurement

TilapiaSize acquires a photograph from an upload, mobile capture, or stable live frame. YOLOv8 locates each candidate fish with a bounding box. The backend matches each detection to a YOLOv8 segmentation mask and refines the mask with SAM 2. Fish without a usable outline receive no measurement or grade.

OpenCV extracts the external contour and uses principal component analysis to measure its spans along two perpendicular axes. The longer span estimates length and the shorter span estimates width. For the calibrated 30 cm setup, the ruler-based image scale converts the spans into physical dimensions, reported in centimeters.

The system assigns the grade using the unrounded estimated length. A fish below 20 cm is Small. A fish at least 20 cm but below 29 cm is Medium. A fish measuring 29 cm or more is Large. Width is reported alongside length. The inspection result can be saved to a named batch.

![Figure 2. TilapiaSize detection, measurement, and size grading workflow.](<TilapiaSize detection and measurement.png>)

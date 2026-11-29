# Camera setup for tilapia inspection

Use a fixed overhead station. Mount the phone with its rear camera facing straight down. Measure **30 cm from the lens to the surface where the fish rests**. Mark the phone mount and board positions so they can be reproduced.

## Set up the station

1. Use the same phone, rear lens, camera mode, and zoom used for the ruler photos. Lock the orientation. A change of lens, crop, or zoom changes the scale even when the file dimensions stay the same.
2. Put a flat, matte board under the camera. Use even light from the sides and adjust it until both the snout and tail are visible without glare or hard shadows.
3. Start with one fish. Lay it straight on its side near the center, with space around the snout, fins, and tail. For group photos, leave a visible gap between fish.
4. Use the **432 × 432 workflow** if you can reproduce the original ruler-photo crop and framing. Its scale is **1.14 px/mm**. Resizing an arbitrary photo to a square does not reproduce that calibration.
5. If using the original **2976 × 3968 portrait workflow**, upload the original framing. Its estimated scale is **9.8 px/mm**. Detection on the latest portrait set succeeded in only 6 of 20 photos, so check detection separately before relying on this workflow.

## Verify once, then use without a ruler

Take a setup photo with a ruler beside the fish on the board. A 10 cm segment should span about **114 pixels** in the calibrated square image or **980 pixels** in the calibrated portrait image. Measure on the actual upload file. If the span differs appreciably, check the mount, zoom, and crop before using the centimeter output.

For a separate accuracy check, hand-measure the snout-to-tail length of several fish across the size range. Compare each physical measurement with the app result and record the absolute difference in centimeters. Also record missed detections. Repeat this check if the phone, mount height, zoom, or crop changes. Routine inspection photos can omit the ruler once the setup is verified.

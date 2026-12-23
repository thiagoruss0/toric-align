# ToricAlign

ToricAlign is an open-source iPhone app that helps align **toric intraocular lenses (IOLs)** during cataract surgery. A gravity-leveled reference photo is taken at the slit lamp with the patient seated. At the surgical microscope, through a beam-splitter adapter (MicroREC, rear camera, landscape), the app overlays the reference, a limbal protractor and the target axis on live video, and registers scleral vessels to correct for cyclotorsion. It makes no network calls, keeps all data on the device, and includes a per-case validation log with CSV export.

> **Investigational use only.** This is an aid, not a medical device: it does not replace
> clinical judgment or biometry, and it has no regulatory clearance (ANVISA, FDA, CE).
> Check it against a standard method (ink marking/Mendez ring) in the first cases.
> Commercial distribution in Brazil would require registration as medical device software
> (ANVISA). Provided as is, without warranty.

![Surgery screen: a drawn eye with the cyan degree ring on the limbus, the green target axis at 105°, the yellow incision and a green notice with the result of the automatic registration](docs/images/app-surgery.png)

*The surgery screen in the simulator, with a drawn eye. The eye was rotated by 8.0° and the
automatic registration read +7.8° from the vessels, so the degree ring, the target axis (green)
and the incision (yellow) turned with it. The purple controls exist only in the simulator.*

To try it without a patient or a microscope, the repository includes a
[virtual eye](#bench-virtual-eye): a page that draws an eye with known measurements on a
computer screen, to point the iPhone at.

Licensed under [Apache-2.0](LICENSE). Issues and pull requests are welcome.

Status: **v0.3.13** (`MARKETING_VERSION`), on the iPhone 12 Pro as a development build
since 2026-12-21, to record and check the hand gestures; **not yet checked under the
microscope** and not validated on real eyes. Before that the device ran v0.3.12 (commit
`a29b991`). 0.3.11 was a device-only build with no commit of its own. iOS 17+, iPhone only,
landscape only, 364 unit tests (including a replay of the 185 two-finger touches recorded on
the iPhone).

## Why it exists (evidence)

- Freehand manual marking is off by **3.2–4.6°** on average; smartphone apps bring that down
  to **1.3–2.6°** (toriCAM/Pallas 2018; iToric/Khatib 2020, ICC 0.88 vs VERION).
- The largest error is in the **intraoperative transfer**: even with a good reference, the
  total error doubles depending on the transfer instrument (4.0° vs 8.4°, Lipsky 2019).
  A digital overlay at the microscope replaces that step, which is what VERION does.
- **Cyclotorsion** from seated to supine: mean absolute value ~4°, ≥5° in 40% of eyes, up to
  ±12° (Nature Sci Rep 2020, 107 eyes). That is why the reference is captured **seated**.
- Each **1° of misalignment ≈ 3.3%** loss of the toric effect (3° ≈ 10%; 30° = 100%).
- Total error target for the system: **≤ 3°**.

## Two iPhones (slit lamp + microscope)

The app runs on separate devices: here, an **iPhone 12 Pro at the slit lamp** and an
**iPhone 14 Pro on the microscope's MicroREC**. Capture, mark and plan on the first one;
inside the case, use **Transferência entre iPhones** (transfer between iPhones), which has
two routes:

- **Salvar no iCloud Drive** (save to iCloud Drive): writes the `.toricase` to the folder you
  choose; on the other iPhone (same Apple ID), tap **Importar** (import) on the home screen or
  open the file from the Files app. Route verified in the field, office → operating room.
- **Preparar envio direto → Enviar** (prepare direct transfer → send): AirDrop, WhatsApp or
  any share sheet destination; on the other iPhone, tapping the file opens ToricAlign and
  imports it.

When the file arrives through "open in" (AirDrop, Files), iOS leaves a copy in
`Documents/Inbox`; since 0.3.10 it is deleted after the import. The original file picked in
**Importar** stays where it is.

A `.toricase` is a JSON file with the case, the markings, the plan and the reference photo
embedded as JPEG. Importing the same case again replaces the previous version (same id).
Apple's free signing lasts 7 days and counts per device, so both have to be reinstalled
within that interval.

## Clinical workflow

The app's interface is in Brazilian Portuguese. Button names and messages are quoted below as
they appear on screen, with the English meaning next to the first use:

| On screen | Meaning |
|---|---|
| **Rastrear** | Track: the ring follows the eye |
| *Procurando vasos* / *Rastreando* | Looking for vessels / Tracking |
| *segue o olho* | Follows the eye: the overlay turns with it |
| *Confira o giro* | Check the rotation: the ring follows the limbus, but the rotation could not be measured |
| *Confira o círculo* / **Usar círculo** | Check the circle / Use circle |
| **Auto** | Automatic vessel registration |
| **Detectar limbo** | Detect limbus |
| **Foto** | Reference photo: show, hide, opacity |
| **Incisão** | Incision |
| **Estabilizar** | Stabilize with the gyroscope |
| **Gravar** | Save the surgery to the case |
| **Gerar relatório** | Generate report |
| **Modo livre** | Free mode, without a case |

The screens below come from the simulator, with a drawn eye and a demo case. No image in this
repository shows a patient. The surgery screen (step 4) is at the top of this page.

| 1. Reference photo | 2. Marking |
|---|---|
| ![Capture screen: the green degree ring locked on the limbus of a drawn eye](docs/images/app-capture.png) | ![Marking screen: limbus circle, degree scale, three numbered vessel landmarks, target axis and incision](docs/images/app-marking.png) |
| The ring follows the eye, here off-center on purpose. The red warning says the iPhone is lying too flat to tell the horizon: the simulator has no gravity sensor. | Limbus circle, three vessel landmarks (yellow) and, once planned, the target axis and the incision. |

| 3. Planning and report | 5. Postoperative result |
|---|---|
| ![Planning screen: target axis at 105 degrees and IOL model on the left, annotated reference on the right](docs/images/app-planning.png) | ![Postoperative result screen: final IOL axis at 107.5 degrees and a deviation of plus 2.5 degrees in green](docs/images/app-result.png) |
| Target axis, IOL and incision, drawn live on the reference. | Final IOL axis and its deviation from the target: green up to 3°. The numbers are made up for the demo. |

A case starts with the minimum: **name (or initials) and eye (OD/OE, right/left)**. No axis is
asked for before biometry. Inside the case there are five steps:

1. **Reference photo**: slit lamp, patient **seated**, head well supported, distance fixation,
   pupil **not dilated**. Gravity records the true horizon at the moment of the shot and the
   photo is saved already leveled (objective 0–180° meridian, even with the iPhone slightly
   rotated in its mount). **±30° limit**: beyond that the reading is considered bad and the
   photo is saved without rotation instead of coming out crooked. If the iPhone is lying too
   flat for gravity to tell the horizon, a red warning appears on screen.
   In the same panel: zoom (starts at 1.5×), AE/AF lock, 180° rotation (for optics that
   deliver the image upside down; the choice is remembered), horizon sign inversion and
   **Rastrear**. Over the video there is a **degree ring** (a number every 10°, 0–180° scale on
   both sides), already rotated by the leveling to show the meridian that will be saved. With
   **Rastrear** on (default), the app looks for the limbus in the video and the ring follows
   the eye: yellow while moving, green when still. Until it finds the eye, or with tracking
   off, a fixed white guide stays in the center. If the camera stops delivering images, the
   ring lets go instead of staying green over a frozen frame. At the shot, the limbus is
   searched for again in the leveled photo and the marking circle starts on top of it.
   After the shot the app goes straight to marking.
2. **Marking**: adjust the limbus circle (drag = center, slider = radius, **pinch = view
   zoom**, which does not change the saved photo) and mark up to 6 **perilimbal/episcleral
   vessels** (the iris dilates in surgery, so prefer vessels!). Tapping a landmark again
   removes it. The target axis only shows here if it already came from the plan.
   The protractor has degrees every 10°, to check the alignment of the photo.
   **Detectar limbo** looks for the limbus in the photo and repositions the circle; a green
   notice asks you to check it and disappears when the circle is moved by hand (if nothing is
   found, it says so in orange and the circle stays where it was). Tapping a button does not
   create a landmark, and a touch on the photo is a drag **or** a landmark, never both.
3. **Planning and report**: with the **biometry** in hand: target axis (0–180°, 0.5° steps),
   main incision (0–359°), IOL and notes, all on top of the reference already marked.
   **Gerar relatório** produces a preoperative image (patient, eye, axes, IOL and the annotated
   photo with limbus, protractor, landmarks, green axis and yellow incision) to share or
   archive. The **keratome width** (2.2 or 2.4 mm) is chosen here and applies to every case on
   this iPhone: it is a device preference, not case data, and does not travel in the
   `.toricase`.
4. **Surgery**: microscope, patient **supine**. The reference appears as a ghost over the live
   video; rotate it until the vessels match. That rotation absorbs cyclotorsion + mounting
   rotation. The ghost **does not cover the iris**: the photo is cut out by a disc of 95% of
   the limbus radius, because in surgery the pupil is dilated (the iris in the photo no longer
   matches) and that is where the lens and the capsulorhexis are. What remains is the sclera
   with its vessels and the limbal edge; the yellow landmarks stay whole. The limbal
   protractor (cyan, with a dark outline), the target axis (green), the incision (yellow) and
   the rhexis circle follow the registration, with fine adjustment of ±0.1° and ±1°. Without a
   saved plan, the top bar warns **SEM EIXO — defina no Planejamento** (no axis, set it in
   planning).
   **Rastrear** (on by default, remembered between uses): limbus tracking carries the overlay
   along when the patient moves the eye: **position, size and, with a reference photo, the
   rotation**, so the axis stays on the eye when it rotates. The circle comes from the photo
   too: the ring only follows the
   circle whose surrounding **vessels are the ones in the photo**: a dilated pupil may have
   the sharpest edge in the image and still does not fool it. The button says what is going
   on: *Procurando vasos* (orange), *Rastreando* (yellow while the eye moves, green when
   still). The top label then reads *segue o olho* (follows the eye) next to the rotation.
   The **±0.1° and ±1° buttons** correct it: the correction is shown (*ajuste +0.5°*), goes
   along with the eye, and **Auto** removes it. Turning with two fingers has no effect while
   the rotation is tracked, and a notice says so: an accidental turn would be an error in the
   axis. The overlay only turns when the rotation is proven (see *The overlay turns with the
   eye* below). If the limbus is found but the rotation is not proven, the button says
   *Confira o giro* (orange), the axis stays where it was, and it belongs to the hand and to
   **Auto** again. When the overlay turns by more than 15° on its own, a notice says it. With no
   match at all, after about 10 readings a notice asks you to put the
   ring on the limbus and rotate it until the photo coincides. **Without confirmation the ring
   stays where the surgeon put it.** With the eye locked, dragging and pinching do not move the
   overlay (a notice says so and disappears in 5 s); to adjust by hand, turn **Rastrear** off.
   **Without a photo** (free mode, or a photo with no usable vessels), size is what counts:
   tracking only looks for a circle of the size the surgeon gave the ring, by pinching or with
   **Usar círculo**. Before that, whatever it finds is shown as a **dashed orange circle** and
   the ring does not move: this is *Confira o círculo*. Tap **Usar círculo** only if it is the
   limbus, because it may be the **pupil**. When the device zoom changes, the overlay and the
   reference grow or shrink with the image, and zooming back restores the same ring. With zoom
   so high that the limbus does not fit on screen, the ring is drawn smaller than the limbus
   and an orange notice says so. Rotating the image with **180°** turns the overlay too while the
   rotation is tracked; otherwise a 5 s reminder asks to check the rotation and the side of the
   incision again, because the image turns and the overlay does not.
   **Foto**: the eye icon hides and shows the reference photo; the control next to it sets how
   visible it is, from 0 to 100% (remembered between uses). The degree ring and the axes do not
   depend on that setting and are always visible.
   **Hand gestures** (0.3.13): one finger drags the overlay; two fingers open or close to
   change the size (pinch) or turn to change the rotation, and **two fingers never drag**.
   In a mixed gesture only the larger movement counts: rotating does not change the ring size
   and pinching does not touch the axis. If the smaller movement got in (fingers shake as they
   land) and the other one overtakes it, the smaller one is **undone on the spot**: the axis,
   or the size, goes back to what it was before; it can start over, from zero, if it becomes
   the larger one again. A movement that has already gone far on its own (twice the other and
   at least 9° or 15%) is deliberate and stays. **Rotate and then open, without lifting the
   fingers**: once the rotation has stopped, opening or closing by 15% (and twice whatever the
   fingers rotate along with it) already counts as a pinch, even if smaller than the rotation;
   it comes in without a jump. **Open and then rotate** works the same way: once the pinch has
   stopped, turning about 9° already counts as a rotation. That rotation shows on screen, but
   it **only stays if the fingers pause for a moment before lifting**; if they lift without
   pausing, it is the hand turning as it leaves the glass, and the axis goes back to where it
   was. **What counts is what was on screen when the fingers stopped**: a gesture that has
   already passed 9° or 15% and in which the fingers stopped is no longer undone by what comes
   next. The second gesture of a touch counts from where the fingers were resting, and going
   back over where they had already been does not count.
   A pinch only starts after the fingers open or close by 3%, and continues from there without
   a jump; bringing the fingers back to where they landed returns the ring and the axis to what
   they were. A finger resting on a button or control **freezes the overlay gestures**, without
   a notice, until all fingers leave the screen. With **Rastrear** on and the eye locked, the
   two-finger rotation still works, and whoever rotates twice as much as they opened the
   fingers does not need to pause before lifting. A pinch made with the eye locked **has no
   effect until the fingers lift**, even if tracking loses the eye halfway through; the next
   pinch works normally.
   **Incisão**: a straight yellow line over the limbus, at the planned meridian, **to scale**
   with the keratome width (2.2 or 2.4 mm, switchable on the same screen), with a cap at each
   end. The scale assumes an 11.7 mm limbus (see [Technical decisions](#technical-decisions-from-the-research)).
   The screen does not turn off while capture or surgery is open.
   **Estabilizar**: uses the gyroscope to keep the overlay still if the iPhone/microscope
   rotates; the visual alignment is always the truth, and any manual adjustment re-zeroes the
   rotation reference.
   **Gravar** saves to the case what the app did: the rotation applied, whether it came from
   the vessels (tracking or **Auto**) and with what confidence, and whether the gyroscope was
   on. Step 4 is then marked as done, and these covariates go into the validation CSV along
   with the postoperative data.
5. **Postoperative result**: slit lamp, pupil **dilated**, IOL marks visible: the **final IOL
   axis** (0–180°, 0.5° steps, with fine buttons), the **manual mark** (ink/Mendez) if the
   surgery was also marked that way, the **residual cylinder** of the refraction (0.25 D
   steps), date and notes. The panel next to it shows live the **app → IOL deviation**, the
   smallest rotation between the target and final axes on the 180° circle (175° → 3° is 8°, not
   172°), green up to 3°, with the estimated loss of toric effect (≈ 3.3%/°). The step only
   opens once the target axis exists in the plan. This is the validation record: the home
   screen aggregates the cases with a result (mean ± SD of the deviation, fraction ≤ 3°,
   fraction with cylinder ≤ 0.50 D) and exports everything to CSV.

The home screen also has **Modo livre**: protractor and target axis by slider, without a
reference photo. It is a digital Mendez ring for a quick check.

## Technical decisions (from the research)

- **Forced 1x wide** camera (`.builtInWideAngleCamera`): the other lenses sit off the optical
  axis of the adapter. Initial digital zoom of 1.5× to crop the circular field.
- **AE/AF lock** (and why): the coaxial red reflex in a dark scene fools auto-exposure, so lock
  it before capturing/operating.
- Preview, photo and video frames get the same rotation angle from the interface, so that what
  the surgeon sees, what is saved and what the automatic registration analyzes are always in
  the same orientation.
- **Automatic limbus**: looks for the circle where brightness rises the most from inside out
  (dark iris → light sclera), measured only on the lateral ±40° arcs (3 and 9 o'clock), where
  the eyelid does not cover; then it fits a circle to the edge points. It runs on a reduced
  gray image (160 px wide for video, 400 px for the photo). Tracking only locks after 2
  consecutive detections of the same target and holds the lock through 2 misses (a blink). A
  video frame older than 0.5 s is no good: a stopped or interrupted camera counts as a miss and
  releases the lock. A result with low contrast, or with the edge seen on one side only, is
  rejected, and the circle stays where it was. Tested only on drawn eyes.
- **Limbus by its vessels** (`LimbusVesselLocator`, `LimbusReader`): on the iPhone, tracking
  jumped back and forth between the limbus and the edge of the dilated pupil (seen on
  2026-12-22). The detector picks the edge with the most contrast, and the pupil's is sharp
  while the limbus is a soft transition. Now the vessels say **which** circle it is and the
  edge says **where** it runs: each candidate circle becomes a signature of 360 values, as in
  Auto, made only of the **thin streaks** of red (eyelid, iris and shadow are wide and are
  removed first); the best one is placed on the dark→light transition found there, and the
  vessels are checked again on that circle. Measured on drawn eyes that took no part in
  any tuning (1,296 readings, on 2026-12-22, before the overlay followed the rotation): **no
  circle off the limbus**; confirmed in 143 of 144 with a
  good image, 138 of 144 with the vessels 50% faded and 81 of 144 with 80%; with no vessels, or
  with another person's eye, none. Limits: **none of these numbers comes from a real eye**;
  vasoconstrictor drops, blood or a lid speculum may prevent confirmation; tracking **does
  not verify the patient's identity**; and **the limbus has to fill at least 10% of the width of
  the image (its radius)**. Farther away than that the app recognizes the vessels but refuses the
  circle, and the button stays on *Procurando vasos* without saying why. It happened on the iPhone
  on 2026-12-23 for most of the first 50 s of a session, until the eye got larger in the image; in
  drawings (40 people, 80 readings per size) the limbus is accepted in 99% at 10.5% of the width,
  1% at 10% and none below, while the vessels match in all of them.
- **The overlay turns with the eye** (`EyeRotationTrack`, `SurgeryRotation`, since 2026-12-23):
  on the iPhone, turning the overlay by hand to a rotated virtual eye left the axis about 3° off
  (≈ 10% of the toric effect) while the app was already measuring the rotation. Now the vessels
  that confirm the limbus also give the rotation, to a fraction of a degree, and the overlay takes
  it. A circle can be right and its rotation wrong: with eyelids over the vessels, a coincidence
  gave errors of up to 26°. So a rotation only moves the overlay when it passes four checks: the
  vessels match at 0.75 or more; the **right and the left side of the eye, each on its own**,
  match the photo and agree within 1.5°; no other rotation comes close; and the vessels also
  match **point by point**, not only summed by direction. Two readings in a row
  have to agree; after three failures the axis stays where it was and goes back to the hand.
  An eye rotated beyond 15° needs a better match (0.80, and 0.88 beyond 45°), because a
  coincidence is easier over the full circle.
- **The overlay tilts with the eye** (`VesselPlaneFit`, `LimbusStretch`, since 2026-12-23): the
  limbus is only round when seen straight on. From the side it is an oval, and each axis shows up
  at its own angle: with 15° of tilt an axis can be 1.0° away from where a round overlay draws it,
  and 1.8° with 20°, even when the rotation is right. The search also looked for vessels around a
  circle, so the rotation stopped being proven. Now, once the limbus is found, the app fits the
  position, size, rotation and oval shape together, comparing the vessels of the photo and of the
  video point by point, and draws the ring, the axes and the photo with that same oval. When the
  measure is lost the shape stays as it was; when **Auto** or the hand turns the overlay, it goes
  back to round, because nobody is measuring the tilt.

  The limits were set on one group of drawn people. This is the only run on new ones, with the
  code frozen (120 people, each eye seen flat like a screen and curved like a real one).
  *Worst axis* is the one, of 12 around the circle, drawn farthest from where it is on the eye:

  | Eye open, 240 readings per line | Rotation applied: before → now | Worst axis on a curved eye, median: before → now | Readings with an axis off by more than 1°: before → now |
  |---|---|---|---|
  | Seen straight on | 240 → 240 | 0.12° → 0.06° | 0 → 0 |
  | Tilted 5° | 238 → 240 | 0.25° → 0.09° | 0 → 0 |
  | Tilted 10° | 223 → 238 | 0.63° → 0.14° | 25 → 0 |
  | Tilted 15° | 183 → 240 | 1.29° → 0.27° | 180 → 0 |
  | Tilted 20° | 118 → 186 | 2.15° → 0.48° | 118 → 7 |

  | Same people, tilted 0 to 15°, 960 readings per line | Limbus found | Rotation applied | Axis off by more than 1° / 2° | Worst axis |
  |---|---|---|---|---|
  | Open, rotated 17 to 180° | 883 | 883 | 0 / 0 | 0.87° |
  | Vessels faded 40 to 60% | 960 | 923 | 0 / 0 | 0.98° |
  | Lids over the vessels, in the photo and live | 593 | 62 | 9 / 1 | 2.08° |
  | The same, eye rotated 17 to 180° under still lids | 141 | 3 | 1 / 0 | 1.22° |
  | Lids over the vessels **only in the photo** | 24 | 0 | – | – |
  | Another person, open | 1 | 0 | – | – |
  | Another person, lids in both | 162 | 0 | – | – |

  What is left: near 20° the limbus is so oval that the search, which looks for a circle, may
  miss it (found in 235 of 240 readings, but in only 148 of 240 when the eye is also rotated
  beyond 17°), and with the lids over the vessels 8 of the 10 rotations applied at 20° had an
  axis off by more than 2°. Lids are still the way to a wrong rotation: in a separate search for
  coincidences, with the same still lids in the photo and live (320 people, 5,760 readings), 6
  wrong ones still got through: three on the same eye, off by 2°, 57° and 117°, and three on
  another person's eye. An eye cut by the edge of the image loses the proof before the limbus:
  with only 1.2 limbus radii inside it, 78% of the readings are proven. And the tilt is measured
  **against the photo**: a photo taken from the side passes its own tilt on to the axes marked on
  it.

  Two rules for using it come out of these numbers. A photo taken with the lids over the limbus
  is a bad reference: with the eye opened by the speculum, tracking finds almost nothing, so
  **hold the lids open when taking the photo**. And tracking still does not verify who the
  patient is. **None of these numbers comes from a real eye.**

  On the iPhone 12 Pro with the virtual eye, before the tilt was corrected (2026-12-23, lids
  open, 1,283 readings with the limbus found) the rotation was proven in 1,177 (92%). With the
  eye still, the overlay was 0.06° off the measure (median). The page was turned in steps of 5°,
  and 25 of the 26 steps were read as 4.8 to 5.3°; the other one, 4.1°, was caught in the middle
  of the movement.

  That session is where the tilt showed up: in 19 s of it, 103 of 161 readings did not prove the
  rotation, and the axis fell up to 2.0° behind the eye. The diary did not record the tilt then, so
  it is the likely cause, not a proven one.

  **The version that corrects the tilt ran on the iPhone 12 Pro the same day**, pointed at the
  virtual eye with the pupil at 70% (medians of each still stretch, read from the diary):

  | On the page | Readings with the rotation proven | Rotation read | Tilt read |
  |---|---|---|---|
  | Tilt 0° | 335 of 349 | −0.02° | 3.1° |
  | Tilt 10° | 38 of 38 | −0.01° | 10.1° |
  | Tilt 15° | 58 of 58 | −0.01° | 14.3° |
  | Tilt 20° | 125 of 125 | −0.02° | 19.6° |
  | Tilt 15°, rotated +10° | 100 of 100 | +10.00° | 14.4° |

  In the 2 minutes after the first tilt, with rotations of ±15° in between, 1,006 of 1,006
  readings proved the rotation, at 7 ms each. While the page went from 0° to 20° and back, the axis
  never moved more than 0.11° from one reading to the next. What the diary holds is the measure:
  that the green line is **drawn** in the right place on a tilted eye was checked only in the
  simulator. With nothing tilted the column still reads about 3°, which is noise or a photo taken
  slightly from the side.
- **What moves the ring** (`TrackedPlacementGate`, `SurgeryOverlayPlacement`): a circle
  confirmed by its vessels carries the overlay, whatever its size (a magnification step on the
  microscope, for example). Without that confirmation, the screen compares the locked circle,
  **at every reading**, with the **reference size**; anything outside the 0.8 to 1.25 range is
  held until the surgeon accepts it, and so is the first lock, because nobody has said yet what
  size the limbus is. Only a confirmed limbus, a pinch, **Usar círculo** and the app's own zoom
  change the reference. Tracking uses the same range to decide whether two readings are of the
  same target. The true radius of the overlay follows the zoom without a limit, so that zooming
  back restores the same ring; only the **drawing** stops at a 600 pt radius. Limits without a
  photo: the rule looks **only at size** (a wrong circle of similar size gets through), and the
  app only knows about the **device's** zoom: after a magnification change on the microscope the
  ring has to be adjusted again. The **180°** rotation does not rotate the registration along
  with it: the screen only reminds you to check.
- **Hand gestures in surgery** (`HandGestureLayer`, `HandTouches`,
  `OverlayHandGestures`, `LayerFingers`): up to 0.3.12 the screen used SwiftUI's built-in
  gestures, with drag, pinch and rotation combined into a single gesture attached to the whole
  screen. After a pinch in which the fingers did not rotate, that gesture stayed busy: the next
  drag, the incision selector and the sliders stopped responding until a regular button was
  tapped. Seen in the simulator with iOS 26, also in 0.3.12; **not checked on the device**. Now
  a transparent layer, underneath the controls, only receives the fingers from iOS. One piece
  says which gesture it is (`HandTouches`), another what it does to the overlay
  (`OverlayHandGestures`), and both are tested without a screen. The reading starts from zero
  every time the fingers lift. Rules: two fingers never drag; in a mixed gesture only the
  larger movement acts (finger opening as a fraction against rotation in radians), so that a
  rotation does not change the reference size of the held lock; what the fingers travel before
  the gesture starts is left out as a dead zone, equal on both sides, so that fingers back
  means overlay back; a pinch starts from 3%; the hand notices by itself when tracking, zoom,
  **Auto** or an adjustment button moved the overlay in the middle of the gesture, and starts
  over from where it is. Limits: the link between the layer and the screen (the delivery of
  touches by iOS and `SurgeryView.handle`) has no automated test, only the proof in the
  simulator; the layer only learns about a finger on a control when one of **its own** fingers
  moves; movement that gets in by mistake at landing shows for an instant before being undone
  (in the recorded pinches, the axis reached 4.9° for less than 0.1 s and went back to zero); a
  small adjustment, below 9° or 15%, followed in the same touch by a larger movement of the
  other kind is treated as leftover and undone, **including a fine 2° or 3° rotation if the
  fingers move apart by more than that as they leave the glass** (not measured: for fine
  adjustment there are the ±0.1° and ±1° buttons); a rotation that restarts after being undone
  discounts what the fingers had already rotated (in a recorded 78° rotation, the overlay
  turned 49°); a pinch that starts without tracking and is undone after tracking locks the eye
  is not undone; a small rotation (1 to 1.5°) with the fingers closing by the same measure may
  take a while to start; a deliberate pinch, even a small one, still changes the reference
  size; a pinch that comes in after a rotation, in the same touch, discounts the first 15% (in
  the recorded gesture of rotating 40° and opening 58%, the ring grows; rotate, stop and open
  was checked on the iPhone in 5 of 6 touches, and the sixth, in which the rotation vanished,
  is fixed only in the test that replays the recorded touches); a rotation that comes in after
  a pinch only stays if the fingers pause before lifting, so rotating and releasing in one go,
  after a pinch, does not count; **four cases in which the rule still fails**, all kept as
  "open defect" in the tests of the 185 recorded touches: a hand that rotates with the pinch
  stopped and pauses before lifting leaves the axis rotated (1 of 94 pinches, 3.6°); a hand
  that turns back after a rotation and pauses before releasing takes the rotation back (1
  case); a rotation in which the fingers close by 18% as they land changes the ring by 4% (1
  case); and fingers that move far apart at the end of a rotation count as a pinch (1 case,
  ring 4.5% smaller). A pinch under 15% followed by the hand turning as it lifts, paused or
  not, still undoes the pinch and rotates the axis: it was not seen in the recorded touches,
  but the rule allows it; rotation by hand discounts what the fingers rotate until it starts
  (6° to 8° of finger produced 1.6° to 5.3° on the overlay), so fine adjustment is done with
  the buttons; and the numbers in the rule were chosen on the touches recorded on 2026-12-21
  and checked in a new session, of 23 touches, on 2026-12-22, on the same iPhone 12 Pro and by
  the same hand: the 7 pinches ended with the axis where it was and the rotations stayed where
  the hand left them, minus the start of the gesture (2° to 16°). In one of them, 22 s long,
  the axis wandered up to 6.1° on screen in the middle of the pinches; that was fixed later,
  without changing any number in the rule, and **checked only by replaying the recorded
  touches**. Still missing on the device: open, stop and rotate in the same touch; a pinch
  under 15%; a pinch with the eye locked; another hand; and the microscope.
- **Gesture diary** (development build only): while the surgeon moves the overlay, the app
  writes to an internal file (`Library/Application Support/Diagnostico/gestos.csv`) where the
  fingers are, which gesture message came out and how the ring and the rotation ended up. It is
  there to measure with real fingers what the tests only simulate. It holds no patient data,
  does not show up in the Files app, and the release build writes nothing. Read it on the Mac
  with `xcrun devicectl device copy from --domain-type appDataContainer`.
- **Tracking diary** (development build only): `rastreio.csv`, in the same folder, stores for
  each reading the circle found, how well the vessels matched the photo, how far the eye was
  rotated and whether that rotation was proven, how far the eye was tilted against the photo
  (`inclinacao_graus`; up to about 5° is noise, worth 0.1° on the axis) and how well the vessels
  matched point by point (`pontos_r`), where the ring was, whether it followed and how long the
  calculation took. It is there to measure on a real eye
  whether the thresholds are well placed. No image and no patient data.
- **Optimized development build**: without compiler optimization, each vessel search took 6 to
  7 s, and the development build is the one that goes on the iPhone. `project.yml` turns on
  `-O` in Debug as well; on the Mac the search dropped to 35 to 53 ms. **Not measured on the
  iPhone yet**.
- **Incision to scale**: the app does not measure millimeters; it converts the keratome width
  into an angle on the limbus assuming a white-to-white diameter of **11.7 mm** (adult mean in
  Rüfer et al., *Cornea* 2005). In a 10.8 or 12.6 mm eye the line is up to about 8% longer or
  shorter than the real cut. The **meridian** of the incision does not depend on that
  assumption.
- CoreMotion with the `.xArbitraryZVertical` reference (no magnetometer, since an operating
  room has too much metal). With the camera facing down, gravity says nothing about rotation
  around the optical axis; stabilization uses the **twist** (rotation around the camera axis,
  from a quaternion relative to a baseline), re-zeroed automatically at every manual
  adjustment.
- Physical safety toggles: **180°** (optical inversion by the beam splitter) and horizon/
  rotation sign inversion, both visually verifiable on the device.
- Data on the device: `Documents/cases.json` and JPEGs in `Documents/references/`. The app
  makes no network calls (there is no `URLSession` or CloudKit in the code). A case only leaves
  the iPhone when the surgeon exports it: AirDrop/share sheet (local) or iCloud Drive, which
  puts the file, with the photo of the eye, on an Apple server. A deliberate choice under LGPD,
  Brazil's data protection law.

## Ideal state (summary)

| Criterion | Status |
|---|---|
| Builds for the simulator (synthetic eye) | ✅ verified 2026-12-03 (`BUILD SUCCEEDED`, Xcode 27.2, iPhone 17 Pro) |
| Unit tests | ✅ 364/364 passing (2026-12-23, iPhone 17 Pro simulator) |
| Bundle reports the project version (`CFBundleShortVersionString`) | ✅ verified 2026-12-03: the built app reports 0.3.13 in the simulator (bundle `Info.plist`); the iPhone 12 Pro also reports 0.3.13 (`devicectl device info apps`, 2026-12-22) |
| Rejects a registration whose rotation is outside the search window | ✅ verified: 137 edge cases, all with low confidence |
| Minimal case (name + eye); axis only in planning | ✅ implemented |
| 5-step workflow: reference → marking → planning → surgery → postoperative result | ✅ implemented |
| Per-case validation record (step 5): deviation on the 180° circle, summary on the home screen, CSV | ✅ verified 2026-12-03: 5 tests (deviation, summary, CSV, transfer, old cases) and simulator with `-demo-outcome` |
| Surgery saved to the case (step 4, **Gravar**): rotation applied, Auto accepted with confidence, gyroscope; eight columns in the CSV | ✅ verified 2026-12-03: tests (transfer, old cases, summary, CSV) and simulator: Auto +8.0° (r=0.76) → Gravar → `cases.json` with `intraop` |
| Installing and running on the iPhone 12 Pro (slit lamp) | ✅ v0.3.12 installed and opened 2026-12-03 with `devicectl` (pairing + `xcodebuild -destination generic/platform=iOS -allowProvisioningUpdates`; running process confirmed with `device info processes`); the first launch required trusting the developer profile in Settings › General › VPN & Device Management; free signing expires on 2026-12-10 (the 2026-12-03 reinstalls did not extend it) |
| Installing on the iPhone 14 Pro (microscope) | ⚠️ **stuck at v0.3.5**: without the search window fix; signing also expired; **reinstall** |
| Camera orientation follows the interface | ✅ verified on hardware |
| Stabilization by twist around the camera axis | ✅ verified on hardware: the overlay stays still when the iPhone is rotated |
| Case transfer between iPhones (AirDrop and iCloud Drive) | ✅ verified in the field, office → operating room |
| Copy of the `.toricase` in `Documents/Inbox` deleted after the import; the original picked in Importar untouched | ✅ verified 2026-12-03: unit test (Inbox is gone; `InboxOld` and the root stay) |
| Reference photo leveled by gravity, with a ±30° limit | ✅ implemented in the app |
| Preoperative report as a shareable image | ✅ implemented |
| Pinch zoom in marking | ✅ implemented |
| Meridian cross 0–180°/90–270° (capture + surgery) | ✅ implemented |
| Degree ring every 10° in capture and marking | ✅ verified 2026-12-03 in the simulator (synthetic eye) |
| Live limbus tracking in capture; limbus detected at the shot; **Detectar limbo** button | ✅ verified 2026-12-03: 22 tests with drawn eyes (eyelid, noise, dilated pupil, frame with no eye, camera that stops delivering frames) and simulator: the ring locks on the displaced eye, follows it when it moves, and the marking circle starts on the limbus |
| A vessel landmark only comes from a tap on the photo (not from a button or a short drag) | ✅ verified 2026-12-03 in the simulator |
| Surgery: limbus tracking carries the overlay (position and size) when the eye moves; **Rastrear** shows the state (0.3.13) | ✅ verified 2026-12-03: tests of the button state and of the fit on screen, and simulator (synthetic eye): the ring lands on the limbus, follows the displaced eye, also with 180° on; a one-finger drag with the eye locked does not move the overlay and the notice disappears in 5 s. ⚠️ **not verified** on a real eye or on the device; rotation is not tracked |
| Surgery: a lock of a different size is held (**Confira o círculo** / **Usar círculo**) and the overlay follows the device zoom (0.3.13) | ✅ verified 2026-12-03: 11 tests of the rule (first lock, blink, pupil at 0.65 of the limbus, 1.6× step, growing target, acceptance, size set by hand) and 4 of the zoom; simulator: at ~2.7× the limbus leaves the frame, tracking locks on the pupil, the ring **stays on the limbus**, the pupil gets the dashed orange circle and **Usar círculo** carries the overlay; when zooming back without accepting, the overlay returns to the limbus by itself. Before this rule the whole overlay shrank to the pupil with the button in green. ⚠️ limits in Technical decisions; **not verified** on a real eye |
| Surgery: with a photo, the ring only follows a limbus confirmed by its vessels; without one, only the size set by the surgeon (2026-12-22; replaces the first-lock rule in the row above) | ✅ verified 2026-12-22: tests with drawn eyes (dilated pupil, eyelid, missing vessels, another person, image rotated 180°) and simulator with the pupil at 0.70 of the limbus: 171 of 171 readings confirmed by the vessels, no change of size, ring on the limbus with the eye moving. Installed on the iPhone 12 Pro on 2026-12-22. On the device, pointed at the virtual eye on the same day: 1,079 of the first 1,090 readings confirmed by the vessels in about 3 minutes of use, average match 0.94, 5 ms per reading, and no change of size above 6% from one reading to the next (a jump to the dilated pupil would be about 30%). ⚠️ **not verified** on a real eye |
| Surgery: with a photo, the overlay turns with the eye, at any angle; the surgeon only corrects with the fine buttons (2026-12-23; replaces the notice of 2026-12-22 that said how far to turn it) | ✅ verified 2026-12-23: tests of the measure, of the lock, of the surgeon's correction and of the gestures (22 more than before); on 130 drawn people never used before, eye open: 1,543 of 1,560 readings turned the overlay, **none off by more than 2°**, worst 0.71°; images of the virtual eye page from −25° to +30° read with at most 0.09° of error; simulator: overlay at +8.0° on opening, +30.0° when the eye turns to 30°, +0.1° correction kept, two fingers without effect, 180° followed, **Gravar** with the measure (8.05°) apart from the correction (0.1°). The day before's version, which only told how far to turn, ran on the iPhone 12 Pro on 2026-12-23: 34 of 34 readings told 22 to 26° for an eye at 25°; turned by hand, the overlay stayed about 3° off the eye for some 20 s, which is what this change removes. **This version ran on the iPhone 12 Pro the same day** with the virtual eye turned by hand from 0° to about +30° and to −30° and back: the overlay followed both ways, 0.06° off the measure (median, eye still); a +1° correction went along with the eye and **Auto** removed it; with the lids closing, the axis did not jump (largest step 1.2°) and the ring let go. ⚠️ For some seconds with the lids open the rotation stopped being followed and the axis was up to 2.0° behind; the likely cause is the tilt of the phone (next row). ⚠️ **not verified**: on a real eye. ⚠️ With eyelids over the vessels, 3 of the 206 rotations applied were off by more than 2° (one by 20.9°) |
| Surgery: with the phone or the eye tilted, the overlay takes the oval shape of the limbus and each axis falls where it is on the eye (2026-12-23) | ✅ verified 2026-12-23 on drawn eyes: 11 new tests; on 120 people never used before, eye open and tilted up to 15°, 958 of 960 readings applied the rotation and no axis was off by more than 0.80° (before: 884 applied, 205 with an axis off by more than 1°); each reading takes 3.4 ms on the Mac (1.5 before). Simulator, eye rotated 8° and tilted 16°: the diary read 8.1° and 16.1°, the ring followed the oval of the limbus and the 105° axis was drawn at 113.7° on the screen (113.8° by the geometry, 113.0° without the correction). On the iPhone 12 Pro the same day, pointed at the virtual eye tilted 10, 15 and 20°: tilt read as 10.1, 14.3 and 19.6°, rotation within 0.02° of the page (median) and proven in every reading; tilted 15° and rotated 10°, 10.00°. ⚠️ **not verified**: on a real eye, and the line drawn over the marks of a tilted eye on the iPhone's screen. ⚠️ near 20° the limbus may not be found, and lids over the vessels still allow a wrong rotation now and then |
| Surgery: reference photo adjustable from 0 to 100%; cyan ring and axes with a dark outline, always visible (0.3.13) | ✅ verified 2026-12-03 in the simulator: with the photo at 100% the ring, the green axis and the incision stay legible; the setting is remembered between uses. ⚠️ **not verified** under the microscope light |
| Main incision in yellow, to scale with a 2.2 or 2.4 mm keratome, in surgery, marking and the report (0.3.13) | ✅ verified 2026-12-03: geometry tests (half-angle, ends, labels) and simulator: 2.4 mm draws a longer line than 2.2 mm and the top bar shows *Incisão: 120° · 2,4 mm*. ⚠️ the scale assumes an 11.7 mm limbus (error of up to ~8%); **not checked** against a real keratome |
| Screen does not turn off in capture or surgery (0.3.13) | ⚠️ implemented, **not verified**: the simulator does not turn the screen off; check on the device |
| Surgery: hand gestures in a layer of their own; a pinch no longer blocks the drag, the incision selector or the controls (0.3.13) | ✅ verified 2026-12-04: 84 tests of the pieces (43 of the finger reading, 31 of the effect on the overlay, 6 of the finger count, 4 of the recognizer) and simulator: pinch without rotating → switch the incision to 2.4 mm → drag the ring → use the zoom, everything responds; a 20° rotation changes the rotation and **not** the ring size; two fingers moving together do not drag; with one finger on a control the other does not move the ring, and dragging comes back after all of them lift; with **Rastrear** on, a drag shows the notice, a pinch does nothing and a rotation rotates; swiping from the left edge does not leave the screen; the buttons respond after the pinch. The marking screen, which does not use rotation, does not get stuck after a pinch. ⚠️ the blocking was only seen in the simulator (iOS 26); **none of this was checked on the device**; in the simulator the fingers arrive in wide steps (5° per reading), so the loss at the start of a rotation looks larger than with a real finger |
| Independent reviews of the 0.3.13 gestures (reviewers who did not write the code, a skeptic trying to refute each finding, and mutation testing: change one line of code and see whether any test notices) | ✅ three rounds, 2026-12-03 and 04: 6 findings confirmed in each. Fixed with a test that failed before: a finger on a control let the pinch start over; a rotation changed the reference size of the lock; **Auto** in the middle of a rotation was undone by the next movement; and, in the third round, what the gesture swallowed before starting did not come back with the fingers (opening 4% and going back left the ring 4% smaller, and rotating 8° and going back after a pinch left the axis 5.8° to the opposite side). Also fixed, as a rule decision: a pinch ignored by tracking became valid again if the eye was lost with the fingers on the glass, and changed the reference size; now it has no effect until the fingers lift. The two points left open were measured on the iPhone 12 Pro on 2026-12-21 (gesture diary, 40 two-finger gestures) and fixed: a rotation tremor at landing let the pinch rotate the axis (up to 34° in the middle of the gesture; in 4 gestures the axis ended 2° to 11° off), and closing the fingers before rotating shrank the ring. Now the movement that is overtaken by the other is undone on the spot. An independent review of the first version of this fix (2026-12-21) found 4 points, and 3 were fixed with a test: a pinch that stopped at 1.5 times still left the axis 11.8° off (the rule waited for the pinch to reach twice the rotation); undoing after Auto changed the rotation applied a rotation nobody made; and the undo released too early the pinch that tracking had ignored. The fourth remained as a known limit (a pinch started without tracking and undone with it locked). Recomputed with the final rule in a copy of the calculation outside the app, the 40 gestures end without the leftover: in the 32 pinches the axis ends at 0°, and in the 8 rotations the size does not change. ✅ verified on the iPhone 12 Pro on 2026-12-21, with new gestures and tracking off (14 two-finger touches, read from the diary): in 7 pinches, from 1.06 to 2.5 times, the axis did not leave 0.00° from start to finish, with the line between the fingers rotating up to 16.5°; in 11 rotations (6° to 40° of finger) the ring size did not change, and the rotation stayed where the fingers left it. ⚠️ the final rule did not go through a new independent review; and rotating and then opening in the same touch did not change the size (see the limits in Technical decisions) |
| 180° rotation remembered between uses, one for capture and another for surgery (0.3.12) | ✅ verified 2026-12-03 in the simulator, on both screens: turned on, app closed and reopened, it stays on (in capture the ring follows the rotated eye). 0.3.12 is installed on the iPhone 12 Pro; **still to be checked on the device's screen** |
| Image mirrored by the optics (left and right swapped) | ✅ slit lamp: **does not mirror**, checked in the field by Dr. Thiago on 2026-12-03 (printed text is legible with 180° on), so the 180° rotation is enough there. ⚠️ Microscope: **not verified**. The app has no mirror control; if any optics mirror the image, a 30° axis becomes 150°, and that has to be handled along the whole chain (screen, saved photo, tracking, registration) before use |
| Second independent review of the device path (code only, without running it) | ✅ done 2026-12-03: no critical defect; two findings fixed: green ring over a stopped frame (with a test that failed before and passes now) and a shutter that could get stuck if the photo did not come back (no test of its own; in the simulator the shutter still saves and opens marking) |
| Initial 1.5× zoom applied to the real camera | ⚠️ fixed in 0.3.11, **not verified on the device**: up to 0.3.10 the dial opened at 1.5×, but the camera only received the zoom when the control was touched (the value was set before the camera existed). Now the requested zoom is delivered as soon as the camera is ready: 2 tests, one of them failed before the fix. Still to be seen on the iPhone's screen whether capture opens already zoomed in |
| App icon generated by code (`Tools/GenerateAppIcon.swift`) | ✅ compiled into the bundle |
| Gravity horizon at the slit lamp, with a patient | ⚠️ **not verified** |
| Automatic registration on a real eye (real scleral vessels) | ⚠️ **not verified**: synthetic eye only |
| Limbus tracking and detection on a real eye, at the slit lamp | ⚠️ **not verified**. With the real camera, tracking ran in the surgery screen on 2026-12-22 and jumped between the limbus and the dilated pupil; with the fix, on the same iPhone and pointed at the virtual eye, it stayed on the limbus (row above). To check on a real eye: whether the video frame covers the same field as the image on screen, the fit of the ring when the 4:3 image leaves black bars (the calculation has a test, the screen was never seen), heating and smoothness on the iPhone 12 Pro, and the slit lamp light |
| Bench virtual eye (`Tools/olho-virtual.html`): an eye drawn on the Mac's screen, to point the iPhone at and test without a patient | ✅ verified 2026-12-03 **without a camera**: images of the page run through the app's limbus detector and vessel registration (same code, compiled on the Mac): limbus found less than 1 px from the drawn one, centered and off-center; a +10° rotation read as 9.99°, −7.5° as −7.37°, +10° with the image upside down as 10.01° and +10° with the eyelids 35% closed as 9.96°; closed eye, no limbus. Blinking every 1 s measured on the page: one blink every 1000 ms, stopping when turned off or reset. With the iPhone 12 Pro pointed at the screen (2026-12-22): tracking works, numbers in the row on tracking with a photo. ⚠️ **not verified** that way: the rotation **Auto** reads |
| 180° toggle on the microscope's real optics | ⚠️ implemented, **not verified** on the optics |
| Gyroscope drift over the course of a surgery | ⚠️ **not measured** |
| Clinical validation vs manual marking (≥ 40 eyes) | ⏳ pending: 0 eyes recorded; the app now collects (step 5) and exports the CSV, protocol at the bottom |

Since 0.3.8 the `Info.plist` generated by XcodeGen reads `$(MARKETING_VERSION)` and
`$(CURRENT_PROJECT_VERSION)` from the build settings (up to 0.3.7 it was fixed at **1.0**, with
the real version only in the commit message). The same `project.yml` declares that a
`.toricase` is imported by copy (`LSSupportsOpeningDocumentsInPlace = false`), which is what
the code does: it reads the file once and writes the case and the photo to its own storage.

## Automatic registration (v2)

In surgery: align the circle to the limbus (drag + pinch), then tap **Auto**. The button only
exists when the case has a reference photo. The algorithm (`VesselRegistration.swift`, no
external dependencies):

1. samples a ring of 1.08–1.40× the limbus radius in both images;
2. turns the vessel pattern into an angular signature of 360 bins
   ("redness" response R − (G+B)/2, normalized per ring against illumination);
3. correlates the signatures in a **±15°** window around the current rotation
   (published cyclotorsion reaches ±12°) with subdegree refinement;
4. applies the rotation only if confidence is medium/high; otherwise it warns and keeps the
   manual one;
5. **peak at the edge of the window ⇒ low confidence, always.** If the real cyclotorsion falls
   outside ±15°, the peak hits the limit and the number returned would be the edge, not a
   match: one measured case would give **42.5° of error applied in green**. Above 15° it is not
   physiological cyclotorsion but a rotated mount or a misplaced circle, so the honest answer
   is to refuse and ask for a manual adjustment.

The algorithm solves **rotation only**: center and scale remain up to the surgeon. Manual
adjustment is the final truth; Auto is an assistant, as in VERION. While tracking already
measures the rotation, the same button only removes the surgeon's fine correction. **Known
problem:** with eyelids over the vessels, Auto can accept a wrong rotation. On drawn eyes with
lids in the photo and live, 62 of 393 accepted results were off by more than 2° (up to 22.6°);
with the eye open, none of 780 (2026-12-23). The unit tests
(`ToricAlignTests`) require it to recover known rotations from −12° to +12° with an error
≤ 0.75°, to get it right with a shifted search window (centered at +6° for an eye at +9°), to
return `nil`, not a guess, on an image without texture, to refuse every rotation outside the
window (137 edge cases) and to keep accepting good registrations inside it.

**Weighting the correlation by the surgeon's landmarks was implemented, measured and removed.**
In four rounds of blind critique it showed no gain in accuracy (a tie within the noise on
synthetic images) and opened three distinct ways to raise confidence unduly: a correlation
number above 1, a grade promotion and an inflated margin. The landmarks still serve as a visual
anchor for manual adjustment, which is where they proved useful. Decision of 2026-08-17, commit
`e68aa1a`.

## Running it

```bash
cd toric-align && xcodegen generate

# simulator
xcodebuild -project ToricAlign.xcodeproj -scheme ToricAlign \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build

# tests: the test target has no Info.plist of its own, the flag generates one
xcodebuild -project ToricAlign.xcodeproj -scheme ToricAlign \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  GENERATE_INFOPLIST_FILE=YES test
```

On a physical iPhone: open `ToricAlign.xcodeproj` in Xcode, change the Team in
Signing & Capabilities (`project.yml` already carries a `DEVELOPMENT_TEAM`), connect the device
and run. With a free Apple ID the app stops opening after 7 days; reinstall it from Xcode.
Minimum iOS 17, iPhone only, landscape only.

The simulator has no camera: the app draws a **synthetic eye** with asymmetric vessels, and the
surgery screen gets four purple controls: **Ciclo** (cyclo), the simulated cyclotorsion (±30°),
to practice registration without a patient; **Olho** (eye), which moves the eye off-center so
that tracking has something to follow; **Pupila** (pupil), which opens already dilated, as in
surgery; and **Inclin.** (tilt), from 0 to 20°, toward 45°. The synthetic eye does not move away from the center when the zoom goes up, as a
real eye would: with **Olho** away from zero, zoom and position do not match.

### Bench virtual eye

The virtual eye is a drawn eye with known measurements, shown on a computer screen, for testing
the app on a real iPhone without a patient. Open
[`Tools/olho-virtual.html`](Tools/olho-virtual.html) in the Mac's browser (double-click the
downloaded file; a single file, no internet, nothing to install) and point the iPhone at the
screen as if it were the eye.

![Virtual eye page: on the left, the control panel, in Portuguese; on the right, a drawn eye with scleral vessels, a dilated pupil and toric IOL marks, surrounded by a degree template](docs/images/virtual-eye-panel.png)

*The page with cyclotorsion at +8.5°, the pupil dilated to 70% and the toric IOL marks at 105°
on the eye. The box at the top of the panel gives the answer the app should find: with the eye
rotated, the IOL is at 113.5° on screen.*

The drawing is always the same, so the reference photo and the "surgery" see the same eye. It
has the colors and proportions of the simulator's synthetic eye. The degree template around it
does not rotate with the eye: it is the fixed truth to check the app's ring against. The page is
in Portuguese:

| On the page | What it does |
|---|---|
| **Movimento do olho** (eye movement) | Still, slight tremor, slow drift or gaze jumps; the text below it says what the app's ring should do in each |
| **Ciclotorção** (cyclotorsion) | Rotates the eye from −30° to +30° (positive = counterclockwise, as in the app). The ← → keys move it by 0.5°, or by 5° with Shift |
| **Inclinação do olho** (eye tilt) | From 0 to 20°, toward 45°, as if the eye were seen from the side: the 0° and 90° axes are the ones that move the most. With the IOL marks on, the box at the top says where their axis shows up |
| **Pupila** (pupil) | From 20% to 75% of the limbus radius: small for the reference photo, dilated for surgery |
| **Pálpebras fechadas** (eyelids closed) | Closes the lids by any amount. **Piscar** blinks once, **Fechar 2 s** closes for 2 s, **Piscar a cada 1 s** turns one blink per second on and off |
| **Tamanho na tela** (size on screen) | Makes the eye larger or smaller; drag the eye with the mouse to move it |
| **Gabarito de graus** (degree template) and **Reflexo de luz** (light reflex) | Show or hide the template and the corneal reflex |
| **Imagem de cabeça para baixo** (upside-down image) | Rotates the scene 180°, like the slit lamp optics, to test with the app's **180°** on |
| **Marcas da LIO tórica** (toric IOL marks) | Three dots on each side at the chosen axis, for the alignment step; opens the pupil if it is too small to show them |
| **Tamanho real** (actual size) | Draws the limbus at 12 mm, after calibrating the screen with a ruler |
| **Zerar**, **Esconder**, **Tela cheia** (keys R, H, F) | Reset, hide the panel, full screen |

A quick check of registration and tracking:

1. Leave cyclotorsion at 0° and the pupil at 38%. In a new case, take the reference photo of the
   screen and mark the limbus.
2. Dilate the pupil to 70% and rotate the eye to a known angle within ±15°, for example +8.5°.
3. Enter the surgery step: the rotation at the top should become the one on the page. With
   **Rastrear** off, put the ring on the limbus and tap **Auto**: same number.
4. With **Rastrear** on, choose a movement: the ring should follow the limbus and never jump to
   the edge of the pupil.
5. Rotate the eye on the page to 25°, in one go or little by little: the overlay should turn with
   it, the top label should read about +25° and *segue o olho*, and the vessels of the photo
   should stay on the ones on screen. Hold the phone square to the screen: turning it adds its own
   degrees.
6. Turn on the IOL marks and set **Eixo da LIO no olho** to the axis planned in the app: the three
   dots should fall on the green line. The dots are the marks engraved on the lens, so the page
   draws them, not the app, and they stay at whatever axis that control has; away from the green
   line they mean a lens that has not been rotated into place yet.
7. Take the tilt to 15°: the ring should become oval with the limbus, and the green line should
   stay on the marks.

Set the screen brightness to maximum, dim the room and avoid reflections on the screen. What this
exercises is the device path (camera, focus, tracking, registration) with a known answer. It does
not replace a real eye: a screen has its own glow and may cause banding in the image, and real
vessels, slit light and eyelids only show up at the slit lamp. What has and has not been verified
with it is in [Ideal state](#ideal-state-summary).

### App icon

The icon is generated by code and versioned:

```bash
swift Tools/GenerateAppIcon.swift \
  ToricAlign/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon1024.png
```

The output is a 1024×1024 PNG with the iris, the protractor ring, a green target axis at 105°
and three vessel landmarks: the surgical overlay itself turned into a brand mark.

## Validation (first cases)

Also mark with the usual method; photograph the final result; measure the deviation between the
app's axis and the axis of the implanted IOL; record mean ± SD. Target: ≤ 3° and residual
cylinder ≤ 0.50 D in ≥ 80% (benchmarks from the literature above).

Since 0.3.8 this record lives in the app itself (step 5 of each case) and is exported from the
home screen with **Exportar CSV da validação** (export validation CSV,
`Services/Validation.swift`):

- one line per case **with** a result, in order of creation; a case without a target axis goes
  out with an empty deviation (the number does not exist, it is not zero);
- Portuguese Excel dialect: `;` as separator, decimal comma, UTF-8 with BOM; dates as
  `AAAA-MM-DD` (year-month-day); a name containing `;` or quotes is quoted (RFC 4180);
- columns: `id; paciente; olho; caso_criado_em; eixo_alvo; incisao; lio; eixo_final_lio;
  desvio_app; eixo_marca_manual; desvio_manual; cilindro_residual_d; medido_em; observacoes`
  (id, patient, eye, case created on, target axis, incision, IOL, final IOL axis, app deviation,
  manual mark axis, manual deviation, residual cylinder in D, measured on, notes) and, since
  0.3.9, the surgery covariates (step 4; empty if **Gravar** was not tapped):
  `rotacao_aplicada; auto_usado; auto_rotacao; auto_correlacao; auto_confianca;
  correcao_pos_auto; giroscopio; cirurgia_em` (rotation applied, Auto used, Auto rotation, Auto
  correlation, Auto confidence, correction after Auto, gyroscope, surgery on).
  `desvio_app` = final axis − target and `desvio_manual` = manual mark − target, both signed and
  folded into [−90°, +90°). `rotacao_aplicada` is the total rotation of the overlay
  (cyclotorsion + mounting) in (−180°, 180°]; `correcao_pos_auto` = applied − proposed by Auto,
  how much the surgeon corrected by hand after the automatic registration. Since 2026-12-23
  "Auto" in these columns also covers the rotation applied by tracking, which is the same
  kind of registration; the CSV does not say which of the two it was.

The CSV carries the patient's name as typed in the case (name or initials) and leaves through
the share sheet (AirDrop, Files/iCloud Drive, e-mail) by the surgeon's choice, like the
`.toricase`. The result also travels inside the `.toricase`; files and `cases.json` saved up to
0.3.7 still open, with an empty result (and those from 0.3.8, without the saved surgery).

In the simulator, `-demo-case -demo-outcome` creates the Demo case already with a result
(deviation +2.5°, manual mark at −4°, cylinder 0.50 D) and stays on the home screen with the
summary.

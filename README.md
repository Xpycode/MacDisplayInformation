# Mac Display Information

A small macOS desktop panel that shows the current mode of each online display. Open the app to bring the panel forward. When you switch apps, the panel sits behind regular windows on the desktop. Its position and size are saved.

Each display has a name, desktop role, mode size in pixels, effective “looks like” size, and refresh rate when macOS reports one. Mode pixels refer to the current rendering mode and can differ from a panel’s physical pixel count. The list refreshes when the display configuration changes. Press Command-R for a manual refresh.

## Arranging displays

Each ordinary display card offers the changes that apply to it. **Make Main Display** moves the menu bar to that display. **Mirror** followed by a display name makes the card’s display show that display’s picture, and becomes a **Mirror** pull-down when there is more than one choice. **Use As Separate Display** ends mirroring and places the display to the right of the others. Changes apply to the active login session. Connect AirPlay and Sidecar targets in Control Center first.

## Ingest desk

The panel starts with the connected displays. Once the app sees a Lynx on this Mac, it remembers that observation for this user and shows the ingest card on subsequent launches, including when the converter is offline.

Open the app on the operator’s monitor. The Lynx CHD1802 card shows the Mac’s HDMI refresh rate and desktop role. **50 Hz · Extended** is the intended state. Confirm the picture and recording at the SDI recorder.

Choose **View → Show Lynx in Menu Bar** for a readout while another app is active. An extended output shows its refresh rate, such as **Lynx 50 Hz**. Other states include **Lynx mirrored** and **Lynx offline**. Click the readout to bring the panel forward. The readout starts off and remembers your choice across launches.

1. If the card says **Not detected**, open Control Center → **Screen Mirroring** (**Bildschirmsynchronisierung**). Select **Lynx CHD1802** and extend the desktop.
2. If the Lynx is already online and mirrored, click **Restore second display**. On a two-screen desk this can also restore the operator monitor as primary when the Lynx has become primary.
3. If the extended output has the wrong refresh rate, click **Set to 50 Hz**. This action appears when macOS offers a matching mode at the current resolution, scaling and scan type. **Unreported** means macOS supplied no rate.

Make output changes between recordings. Changes apply to the active login session. Each operator can open the same app from the Mac’s shared Applications folder and read the actual configuration.

## Project layout

| Folder | Contents |
| --- | --- |
| `01_Project/` | Swift source, Xcode project and XcodeGen definition |
| `02_Design/Exports/` | Design asset exports |
| `03_Screenshots/` | App screenshots |
| `04_Exports/` | Local versioned app builds |
| `docs/` | Display specification, design decisions and glossary |

## Build

Open `01_Project/MacDisplayInformation.xcodeproj` and run the **MacDisplayInformation** scheme. The target supports macOS 13 and later. The project definition uses system frameworks and has no external package dependencies.

For a local, ad hoc signed build from the project root:

```sh
xcodebuild -project 01_Project/MacDisplayInformation.xcodeproj \
  -scheme MacDisplayInformation -configuration Release \
  -destination 'platform=macOS' -derivedDataPath 01_Project/DerivedData \
  CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
```

The build produces `01_Project/DerivedData/Build/Products/Release/Mac Display Information.app`. After changing the target definition or adding source files, regenerate the project with `xcodegen generate --spec 01_Project/project.yml`.

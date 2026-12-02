# Desktop display panel

## Problem and scope

Checking whether an external monitor is extending the desktop currently involves opening Control Center and then Displays in System Settings. Build a local desktop readout so the user can see the result as soon as macOS reports the display online. The user activates the device in macOS.

## Acceptance

- Launching the app shows the online displays, their roles and current mode information.
- Selecting an external target in Control Center updates the panel when macOS announces the new configuration. Disconnecting it removes its row.
- A display can mirror an existing screen or extend the desktop. The role follows the current configuration.
- A missing refresh-rate value is displayed as unreported.
- The panel explains where to activate an external display and opens the Displays pane on request.

- For a recognized Lynx, the operator can restore the extended output and then select an advertised 50 Hz mode with matching resolution, scaling and scan type. Verify both operations from live readings.

## Hardware check

With Lynx CHD1802 available, compare the panel before activation, after extending, after mirroring and after disconnecting. Between recordings, verify Restore second display and Set to 50 Hz, then confirm downstream SDI lock and picture at the recorder. Revisit the inventory approach if the display appears in System Settings while the panel continues to omit it.

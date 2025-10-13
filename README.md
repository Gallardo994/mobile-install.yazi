# mobile-install.yazi
adb install / ideviceinstaller integration for Yazi file manager.

# Requirements

- Install Yazi (https://github.com/sxyazi/yazi)
- Install Android Platform Tools (e.g. `brew install android-platform-tools`)
- Install ideviceinstaller (e.g. `brew install ideviceinstaller`)

# Installation

Add the package via: 

`ya pkg add Gallardo994/mobile-install`

Add `plugin mobile-install` to the `keymap.toml`, for example:

```
[[mgr.prepend_keymap]]
on = [ "f", "i" ]
run = [ "plugin mobile-install" ]
desc = "Install onto mobile device"
```
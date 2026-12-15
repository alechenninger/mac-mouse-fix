#  Notes on config

- When you copy over a real `config.plist` to `default_config.plist`, make sure to reset the `State` values
- `Remaps` in `default_config.plist` should be empty.
    - It will be programmatically replaced with one of the `defaultRemaps`

## Radial menus

The app and helper treat a radial menu as a Hold effect in `Remaps`. Its eight items start at the top and run clockwise. Each item stores a preset identifier or a recorded shortcut and its display name.

On disk, `RadialMenuConfig` moves these rows into an optional `RadialMenus` array in the same plist. Each entry keeps the original row and its index. This lets version 24 builds without the editor read all other mappings safely. Increasing the config version would cause those builds to reset the entire configuration on downgrade.

When loading the file, an ordinary mapping with the same trigger and modifiers takes precedence. This preserves edits made in an older build. Saving after removing the last wheel omits `RadialMenus`.

## Version Changes

Here, we document, what exactly changed as we increased the configVersion

**21 -> 22**

- "License.trial.lastUseDate" is now stored in `SecureStorage` instead of config. 
    - This is to prevent bug where trial counter would go up too fast when the user switched between machines frequently (I think it resolves this) (See https://github.com/noah-nuebling/mac-mouse-fix/discussions/743#discussioncomment-8050398)
    - This should require any config repairing.


    Update: [Jun 7 2025] ... Oup we forgot to ever update this. It's probably better to keep comments like these local to the updating code. 

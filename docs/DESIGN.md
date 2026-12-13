# MenuTitle design plan

## Design plan

1. **Archetype**: menu bar extra plus panels plus a Settings window. MenuTitle is an
   accessory app (LSUIElement, no Dock icon, no main window). The product is the
   floating title panel in the menu bar; the Settings window only configures it.
2. **Information architecture**: one level. Settings has six sidebar panes:
   Appearance, Clicking, Title, Position, General, Permissions. No other pages.
3. **Command map**:
   - Settings… — app menu and panel menu; Command-comma while the app is active.
   - Show Menu (panel right click by default, configurable) — panel menu popup.
   - Refresh — panel menu popup.
   - Focus App / Hide App / Minimize App / Quit App — configurable panel and
     menu bar item click actions, no shortcuts (pointer actions by design).
   - Quit MenuTitle — app menu, Command-Q; panel menu popup.
   - Close / Minimize Settings — Window menu, Command-W / Command-M.
   - Edit commands (Undo, Cut, Copy, Paste, Select All) — responder chain while
     Settings is open, for the text fields in Settings.
4. **Empty states**: none. The panel hides when no titled window has focus or
   Accessibility access is missing. Settings panes always have content; the
   Permissions pane shows the access state and a Grant button.
5. **Feeling**: quiet. The title sits still, follows the front app, and never
   asks for attention. Motion is limited to the existing fade and optional
   title scrolling, both off under Reduce Motion.

## Deviations from mac-design

- **Custom Settings window, sidebar panes** instead of a SwiftUI `Settings`
  scene with tabs (settings.md): MenuTitle has no SwiftUI App lifecycle and
  runs as an accessory app with a hand-built `NSApplication`. The Settings
  window keeps the sidebar layout, grouped Forms, apply-at-once behavior, and
  reopens on the last pane. Converting to a `Settings` scene is a lifecycle
  rewrite, not a restyle.
- **Custom panel chrome** (glass or solid background, custom drawing): the
  floating title panel is the app's one job. It must sit in the menu bar,
  avoid the notch and app menus, and read over any wallpaper. Stock controls
  cannot do this. Glass is regular, tinted only when the person picks a
  custom background color.
- **User font sizes below 10 pt**: the title font is content the person
  chooses for their menu bar, not chrome. The 8 pt floor stays.
- **No snapshot mode**: the repo has no screenshot harness yet, so light/dark
  visual review of every surface is not automated. Verify by building and
  opening Settings by hand.

# Compy Keyboard Keys

Physical key delivery on Compy's built-in keyboard:

| Label                | KeyConstant | ok?  |
| :------------------- | :---------- | :--- |
| Esc                  | escape      | ✓    |
| F1                   | f1          | ✓    |
| F2                   | f2          | ✓    |
| F3                   | volume down | ✗    |
| F4                   | volume up   | ✗    |
| F5                   | f5          | ✓    |
| F6                   | f6          | ✓    |
| F7                   | brightness- | ✗    |
| F8                   | brightness+ | ✗    |
| F9                   | f9          | ✓    |
| F10                  | f10         | ✓    |
| F11                  | f11         | ✓    |
| F12                  | f12         | ✓    |
| numlk                | code 143    | ✗    |
| Delete               | delete      | ✓    |
| Tab                  | tab         | ✓    |
| Enter                | return      | ✓    |
| Caps Lock            | capslock    | ✓    |
| ⇧ Shift              | lshift      | ✓    |
| Shift                | rshift      | ✓    |
| Ctrl                 | lctrl       | ✓    |
| Alt                  | lalt        | ✓    |
| PauseBreak           | pause       | ✓    |
| Menu                 | menu        | ✓    |
| Insert (Fn+F12)      | insert      | ✓    |
| Scroll Lock (Fn+F10) | scrolllock  | ✓    |
| Home (Fn+Left)       | home        | ✓    |
| End (Fn+Right)       | end         | ✓    |
| Mute (Fn+F5)         | code 164    | ✗    |
| PgUp (Fn+Up)         | pageup      | ✓    |
| PgDn (Fn+Down)       | pagedown    | ✓    |
| Next (Fn+F6)         | audioplay   | ✓    |
| Prev (Fn+F7)         | audioprev   | ✓    |
| Next (Fn+F8)         | audionext   | ✓    |

F3, F4, F7 and F8 are the keyboard's volume and brightness controls and do not
reach the IDE. The IDE reserves bare F10 in profiling builds and both F12 and
Shift+F12 in development and packaged playback. The latter pair cycles the
console views forward and back. Other F12 chords reach the running program.
F1, F2, F10 and F12 are verified on device. F5, F6, F9, F11 and Ctrl
(`lctrl`) follow from the keyboard hardware capture, key layout and Android SDL
mapping. Physical LÖVE keypress checks for those keys are pending. Other rows
retain earlier key measurements.

The `'copy'` key (USB HID Keyboard Page usage `0x7C`, Linux `KEY_COPY`,
Android `KEYCODE_COPY`) does not exist on Compy's keyboard and reaches LÖVE on
device without generating text input. The IDE logs `Harness input marker #1`
via `Log.info` once at startup and logs the next number (`#2`, `#3`, ...) on
each non-repeat `'copy'` press as a harness input-order acknowledgment. `'copy'`
is not reserved or swallowed: it stays an unbound key and flows through normal
routing (running programs receive it and generic any-key effects apply).

# The simulator's board

`sim_pcb.lua` and `sim_pcb_parts.lua` in `src/examples/microbit`
draw the micro:bit in the simulator. svg2love makes them from
the official drawing of the board, `microbit.svg`:

```
lua transpile.lua microbit.svg sim_pcb.lua 1024 600 parts.txt
```

`transpile.lua` is from the `microbit-svg` branch of
https://github.com/Vadim1987/SVG-to-l-ve-Transpiler.

`parts.txt` lists, by their ids in the SVG, the parts whose
colour the simulator sets: the LEDs of the matrix and their
glows, the serial LED and its glow, and the strips and pads of
the edge connector. They go to `sim_pcb_parts.lua`; the rest of
the board goes to `sim_pcb.lua`. The glows are blurred in the
SVG, which LOVE does not draw, so the simulator leaves them out.

After a new version of the SVG, run the line above again, and
check the ids in `parts.txt` and in `sim_board.lua` against it.

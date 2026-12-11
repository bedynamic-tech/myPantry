# myPantry logo artwork

Layers for building the app icon in Icon Composer. Every file is a 1024x1024 canvas with a transparent background (except `00-background`), so the layers line up when stacked in order.

| Layer | Contents |
| --- | --- |
| `00-background` | Warm cream gradient. Optional: you can use an Icon Composer fill instead. |
| `01-basket-back` | Dark inside of the basket, seen above the rim |
| `02-pasta-box` | Blue pasta box |
| `03-spice-jar` | Yellow jar with purple lid |
| `04-carrots` | Three carrots with leafy tops |
| `05-basket-front` | Woven basket body and rim |

The shapes are flat with soft gradients and no baked-in shadows or gloss, so Icon Composer's Liquid Glass effects can do that work. `preview.png` is a flattened mockup clipped to a rounded square, and `artwork-flat` is the same art without the clip.

To change the art, edit `generate.py`, then run:

```bash
python3 generate.py . && swift render.swift layers/*.svg preview.svg artwork-flat.svg
```

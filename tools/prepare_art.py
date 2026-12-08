"""Slice the supplied transparent generation atlases into Godot sprite assets.
No scenery is baked: all sprites are separate scene objects.
"""
from pathlib import Path
from PIL import Image
import json
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
GENERATED = Path(r'C:\Users\13753\.codex\generated_images\01a25241-6eb4-7ee3-b79d-5e36fb3d5ad7')
SHEETS = [
    ('exec-14b1cab4-b737-419e-bdca-8d315b62142d.png', ['guild','manor','library','market']),
    ('exec-e7239364-2583-4c3c-8828-f95ae8031005.png', ['embassy','tavern','cemetery','gate']),
]
out = ROOT / 'assets/buildings'
out.mkdir(parents=True, exist_ok=True)
source = ROOT / 'assets/art_sources'
source.mkdir(parents=True, exist_ok=True)
(source / '.gdignore').touch()
manifest = {}
for filename, rows in SHEETS:
    im = Image.open(source / filename if (source / filename).exists() else GENERATED / filename).convert('RGBA')
    im.save(source / filename)
    w,h = im.size
    for col in range(4):
        alpha = np.asarray(im.getchannel('A'))[:,col*w//4:(col+1)*w//4]
        counts = (alpha > 35).sum(axis=1)
        spans, start = [], None
        for y, count in enumerate(counts):
            if count > 3 and start is None:
                start = y
            elif count <= 3 and start is not None:
                if y-start > 100:
                    spans.append((start,y))
                start = None
        if start is not None:
            spans.append((start,h))
        assert len(spans) == 4, (filename,col,spans)
        for row, name in enumerate(rows):
            top,bottom=spans[row]
            cell = im.crop((col*w//4, top, (col+1)*w//4, bottom))
            bbox = cell.getchannel('A').point(lambda p:255 if p>35 else 0).getbbox()
            sprite = cell.crop(bbox)
            sprite.thumbnail((640,460),Image.Resampling.LANCZOS)
            path = out / f'{name}_{col+1}.png'
            sprite.save(path)
            manifest[path.stem] = {'size':sprite.size,'source':filename,'cell':[col,row]}
im = Image.open(source / 'dungeon_source.png' if (source / 'dungeon_source.png').exists() else GENERATED / 'exec-3f1e00f3-f9c8-4f1d-b11f-b28d8f843a84.png').convert('RGBA')
im.save(source / 'dungeon_source.png')
bbox = im.getchannel('A').point(lambda p:255 if p>35 else 0).getbbox()
im = im.crop(bbox)
im.thumbnail((600,420),Image.Resampling.LANCZOS)
im.save(out/'dungeon.png')
(out/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding='utf-8')
print(f'Prepared {len(manifest)} building tiers and the dungeon entrance.')

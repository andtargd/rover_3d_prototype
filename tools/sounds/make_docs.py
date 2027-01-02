"""Из list.json делает docs/sounds.md (список) и docs/sounds.html (страница прослушивания)."""
import base64
import html
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
DOCS = os.path.join(HERE, "..", "..", "docs")
ITEMS = json.load(open(os.path.join(HERE, "list.json"), encoding="utf-8"))
GROUPS = dict(engine="Моторы", wheels="Колёса и подвеска", crash="Столкновения", cargo="Груз", zombie="Зомби", plough="Навеска", hook="Крюк", cart="Телега",
              garage="Гараж и покупки", delivery="Доставка", route="Маршруты", ambience="Фон", ui="Интерфейс")
total = sum(len(i["files"]) for i in ITEMS)

INTRO = f"""# Звуки

Звуков {len(ITEMS)}, файлов {total}, лежат в `sounds/`. Послушать: открыть `docs/sounds.html` в браузере.
Ogg Vorbis, моно, 44,1 кГц. У петель в настройках импорта включено зацикливание. Где файлов несколько, играет случайный.

## Как это играет

- `audio/sound.gd`: разовые звуки, `Sound.play("ui/click")` ровно или `Sound.at("zombie/kill", node)` из точки карты.
  Новый файл в `sounds/<группа>/` подхватывается сам, `имя_1`, `имя_2` - варианты одного звука. Здесь же общая громкость (`VOLUME`)
  и звуки кнопок: каждая кнопка щёлкает, погасшая отвечает `garage/denied`.
- `audio/ride_sound.gd`: петли мотора, колёс, скрежета и ветра, удары кузова, ремни. Только читает состояние машины, на езду не влияет.
  Громкость мотора - `ENGINE`, пороги ударов - `LIGHT`, `MEDIUM`, `HEAVY` в км/ч.
- Зомби, навеска, телега, гараж, заказы и маршруты вызывают `Sound` в своих скриптах.
- Проверка: `tests/sounds.gd -- 0 9` (часть 0 из 9). Следит, что каждый файл используется и каждое событие звучит.
"""

SOURCES = """
## Источники и лицензии

- **Kenney** (kenney.nl), CC0: можно в коммерческой игре, указывать автора не обязательно. Взято с GitHub:
  `KenneyNL/Starter-Kit-Racing`, `KenneyNL/Starter-Kit-3D-Platformer`, `Calinou/kenney-interface-sounds`, `Calinou/kenney-ui-audio`,
  `Boyquotes/kenney-impact-sounds-for-godot`. Исходники лежат в `tools/sounds/kenney/`.
- **Синтез**: сделано с нуля скриптом `tools/sounds/make_sounds.py`, чужих записей внутри нет.

Пересобрать: `python tools/sounds/make_sounds.py`, затем `python tools/sounds/make_docs.py` (нужны numpy, scipy, soundfile).

## Если захочется живых записей

Больше всего выиграют моторы и голоса зомби. На BigSoundBank они есть под CC0, но автор сайта просит, чтобы файлы скачивал человек,
а не программа. На странице должно стоять «Free and Royalty Free». Запись надо перевести в Ogg Vorbis и положить под тем же именем; моторам ещё вырезать ровный кусок для петли.

| Что заменить | Страницы |
| --- | --- |
| `engine/moto_*` | [75 cm3](https://bigsoundbank.com/s0603.html), [мотоцикл](https://bigsoundbank.com/s0281.html), [запуск](https://bigsoundbank.com/s0884.html) |
| `engine/car_*` | [мотор 1](https://bigsoundbank.com/s0290.html), [мотор 2](https://bigsoundbank.com/s0291.html), [трудный запуск](https://bigsoundbank.com/s0872.html) |
| `engine/jeep_*` | [большой дизель](https://bigsoundbank.com/s0967.html), [грузовик](https://bigsoundbank.com/s1145.html), [разгоны](https://bigsoundbank.com/s1147.html) |
| `zombie/*` | [зомби 1](https://bigsoundbank.com/s2106.html), дальше по номерам до [зомби 7](https://bigsoundbank.com/s2112.html) |
| `wheels/skid_screech` | [визг шин 1](https://bigsoundbank.com/s2368.html), до [4](https://bigsoundbank.com/s2371.html) |
"""

out = [INTRO]
for key, title in GROUPS.items():
    out.append(f"\n## {title}\n\n| Файл | Когда звучит | Длина, с | Откуда |\n| --- | --- | --- | --- |")
    for i in ITEMS:
        if i["path"].split("/")[0] != key:
            continue
        n = len(i["files"])
        name = f"`{i['path']}{f'_1..{n}' if n > 1 else ''}`"
        span = "петля " if i["loop"] else ""
        a, b = min(f["seconds"] for f in i["files"]), max(f["seconds"] for f in i["files"])
        size = f"{a:.1f}" if f"{a:.1f}" == f"{b:.1f}" else f"{a:.1f}-{b:.1f}"
        out.append(f"| {name} | {i['when']} | {span}{size.replace('.', ',')} | {i['origin']} |")
open(os.path.join(DOCS, "sounds.md"), "w", encoding="utf-8", newline="\n").write("\n".join(out) + "\n" + SOURCES)

rows = []
for key, title in GROUPS.items():
    rows.append(f"<h2>{title}</h2>")
    for i in ITEMS:
        if i["path"].split("/")[0] != key:
            continue
        buttons = "".join(f'<button data-src="{f["file"]}" data-loop="{int(i["loop"])}" aria-label="{html.escape(i["path"])} {k + 1}">▶ {k + 1 if len(i["files"]) > 1 else ("петля" if i["loop"] else "звук")}</button>' for k, f in enumerate(i["files"]))
        rows.append(f'<div class="row"><code>{i["path"]}</code><span>{html.escape(i["when"])} <small>{i["origin"]}</small></span><div>{buttons}</div></div>')
PAGE = """<!DOCTYPE html>
<html lang="ru"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Звуки игры</title>
<style>
body{font:15px/1.45 system-ui,sans-serif;background:#211a16;color:#efe3cf;margin:0 auto;max-width:1040px;padding:24px 16px 80px}
h1{margin:0 0 4px;font-size:26px}h2{margin:32px 0 6px;font-size:18px;color:#ffcc66}
.row{display:grid;grid-template-columns:200px 1fr auto;gap:12px;align-items:center;padding:7px 0;border-top:1px solid #42342b}
code{color:#e0b48a;overflow-wrap:anywhere}small{color:#b09a84;white-space:nowrap}
button{font:inherit;color:inherit;background:#4a382d;border:1px solid #6d5342;border-radius:6px;padding:4px 10px;margin:2px;cursor:pointer}
button:hover{background:#5f4839}button.on{background:#b5532c;border-color:#e07b4c}button:focus-visible{outline:2px solid #ffcc66}
.rig{background:#2d231d;border:1px solid #42342b;border-radius:10px;padding:14px;margin-top:16px}.rig label{display:block;margin:8px 0 0}
input[type=range]{width:100%;accent-color:#e07b4c}
@media(max-width:700px){.row{grid-template-columns:1fr;gap:2px}}
</style>
<h1>Звуки игры</h1><div>__N__ файлов. Петли включаются и выключаются той же кнопкой.</div>
<div class="rig"><b>Мотор в движении</b> <button data-rig="moto">Мото</button><button data-rig="car">Легковой</button><button data-rig="jeep">Джип</button>
<label>Газ <input id="gas" type="range" min="0" max="1" step="0.01" value="0"></label>
<label>Скорость <input id="speed" type="range" min="0" max="1" step="0.01" value="0"></label></div>
__ROWS__
<script>
const DATA=__DATA__;
const live=new Map();
function start(src,loop){const a=new Audio('data:audio/ogg;base64,'+DATA[src]);a.loop=loop;a.preservesPitch=false;a.play();return a}
document.querySelectorAll('[data-src]').forEach(b=>b.onclick=()=>{
  if(live.has(b)){live.get(b).pause();live.delete(b);b.classList.remove('on');return}
  const a=start(b.dataset.src,b.dataset.loop==='1');live.set(b,a);b.classList.add('on');
  a.onended=()=>{live.delete(b);b.classList.remove('on')}});
let rig=null;const gas=document.getElementById('gas'),speed=document.getElementById('speed');
function tune(){if(!rig)return;const g=+gas.value,s=+speed.value;
  rig.idle.volume=1-0.8*g;rig.run.volume=Math.min(1,0.05+0.95*g);rig.idle.playbackRate=1+0.6*s;rig.run.playbackRate=0.6+0.9*s}
gas.oninput=speed.oninput=tune;
document.querySelectorAll('[data-rig]').forEach(b=>b.onclick=()=>{const was=b.classList.contains('on');
  if(rig){rig.idle.pause();rig.run.pause();rig=null}document.querySelectorAll('[data-rig]').forEach(x=>x.classList.remove('on'));
  if(was)return;b.classList.add('on');const p='engine/'+b.dataset.rig;rig={idle:start(p+'_idle.ogg',true),run:start(p+'_run.ogg',true)};tune()});
</script></html>
"""
# Звуки вшиты в страницу: просмотрщики без доступа к соседним файлам тоже их играют.
data = {f["file"]: base64.b64encode(open(os.path.join(DOCS, "..", "sounds", f["file"]), "rb").read()).decode() for i in ITEMS for f in i["files"]}
open(os.path.join(DOCS, "sounds.html"), "w", encoding="utf-8", newline="\n").write(PAGE.replace("__N__", str(total)).replace("__ROWS__", "\n".join(rows)).replace("__DATA__", json.dumps(data)))
print(len(ITEMS), total)

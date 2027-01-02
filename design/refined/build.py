"""Packs Main.dc.html, stage.js and the thumbnails into app.html, using the original prototype's shell."""
import base64, json, pathlib
here = pathlib.Path(__file__).parent
shell = (here / '../../prototype/index.html').resolve().read_text(encoding='utf-8')
old_stage = (here / '../../prototype/source/stage.js').resolve().read_text(encoding='utf-8').strip()
thumbs = [here / 'thumbs' / f'{n}.png' for n in ('camera', 'carafe', 'speaker')]
urls = ', '.join("'data:image/png;base64," + base64.b64encode(p.read_bytes()).decode() + "'" for p in thumbs if p.exists())
page = (here / 'Main.dc.html').read_text(encoding='utf-8').replace('/*THUMBS*/', urls).replace('/*ICON*/', 'data:image/svg+xml;base64,' + base64.b64encode((here / 'icons/dots.svg').read_bytes()).decode())
assert old_stage in shell
shell = shell.replace(old_stage, (here / 'stage.js').read_text(encoding='utf-8').strip())
a = shell.index('window.__SRC=') + len('window.__SRC='); b = shell.index('</script>', a)
shell = shell[:a] + json.dumps(page, ensure_ascii=False).replace('</', '<\\/') + shell[b:]
import re
shell = re.sub(r'<title>.*?</title>', '<title>K Scan</title>', shell, count=1)
(here / 'app.html').write_text(shell, encoding='utf-8', newline='\n')

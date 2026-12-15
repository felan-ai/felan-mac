"""Builds design/felan-mac-app.html as one file, with the styles, script, icons and wallpapers inline."""
import base64
import io
import pathlib
import subprocess
import tempfile

from PIL import Image

here = pathlib.Path(__file__).resolve().parent
out = here.parent / 'felan-mac-app.html'
POINT_SIZE = 80  # The size icons.swift renders at.


def png_uri(image):
    data = io.BytesIO()
    image.save(data, 'PNG', optimize=True)
    return 'data:image/png;base64,' + base64.b64encode(data.getvalue()).decode()


def jpeg_uri(name):
    return 'data:image/jpeg;base64,' + base64.b64encode((here / name).read_bytes()).decode()


# Each icon is an alpha mask, so CSS can paint it in the text color.
def icons():
    names = (here / 'symbols.txt').read_text().split()
    rules = []
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(['swift', str(here / 'icons.swift'), tmp, *names], check=True)
        for name in names:
            alpha = Image.open(f'{tmp}/{name}.png').convert('RGBA').getchannel('A')
            mask = Image.merge('LA', (Image.new('L', alpha.size, 0), alpha))
            width, height = alpha.size
            rules.append(f".i-{name.replace('.', '-')}{{width:{width / POINT_SIZE:.3f}em;height:{height / POINT_SIZE:.3f}em;--m:url({png_uri(mask)})}}")
    return '\n'.join(rules)


css = (here / 'mock.css').read_text().replace('%%WALL_DARK%%', jpeg_uri('wall-dark.jpg')).replace('%%WALL_LIGHT%%', jpeg_uri('wall-light.jpg'))
page = (here / 'page.html').read_text().replace('%%CSS%%', css).replace('%%ICONS%%', icons()).replace('%%JS%%', (here / 'mock.js').read_text())
out.write_text(page)
print(f'Wrote {out.relative_to(here.parent.parent)} ({len(page) // 1024} KB)')

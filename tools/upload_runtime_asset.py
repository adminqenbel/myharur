"""Upload an immutable public logo/image/font via the authenticated owner CLI.

No API key is read, printed or stored by this tool. The Supabase CLI manages its
existing owner authentication. Output is safe public runtime asset metadata.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('file',type=Path)
    p.add_argument('--cli',default=shutil.which('supabase'))
    p.add_argument('--metadata-out',type=Path)
    a=p.parse_args()
    if not a.cli:p.error('Provide --cli')
    content=a.file.read_bytes();extension=a.file.suffix.lower().lstrip('.')
    if extension=='jpeg':extension='jpg'
    kind='font' if extension in ('ttf','otf') else 'image'
    mime={'png':'image/png','jpg':'image/jpeg','webp':'image/webp','ttf':'font/ttf','otf':'font/otf'}.get(extension)
    if not mime or not 0<len(content)<=(2097152 if kind=='font' else 1048576):p.error('Use PNG/JPG/WebP <=1 MiB or TTF/OTF <=2 MiB')
    if kind=='image':
        from PIL import Image
        with Image.open(a.file) as image:
            if image.width>4096 or image.height>4096 or image.width*image.height>8388608:p.error('Image dimensions exceed the runtime budget')
    digest=hashlib.sha256(content).hexdigest();name=f'{digest}.{extension}'
    # ss:/// is the Storage CLI URI, not a filesystem path or arbitrary endpoint.
    subprocess.run([a.cli,'storage','cp',str(a.file),f'ss:///ui-runtime-assets/{name}',
                    '--remote=sknasxzvajxjincdhhub','--experimental','--yes','--content-type',mime,'--cache-control','max-age=31536000'],check=True)
    metadata={'kind':kind,'path':name,'sha256':digest,'bytes':len(content)}
    if a.metadata_out:a.metadata_out.write_text(json.dumps(metadata,indent=2)+'\n',encoding='utf-8')
    print(json.dumps(metadata,indent=2))


if __name__=='__main__':main()

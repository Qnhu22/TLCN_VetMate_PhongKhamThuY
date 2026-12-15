from pathlib import Path
from uuid import uuid4
from io import BytesIO
from flask import current_app, url_for
from PIL import Image, ImageOps, UnidentifiedImageError


def prepare_image(upload, remove, old):
    if not upload or not upload.filename:
        return ('' if remove else old or ''), None
    raw=upload.stream.read(5*1024*1024+1)
    if len(raw)>5*1024*1024:raise ValueError('Ảnh tối đa 5 MB.')
    try:
        with Image.open(BytesIO(raw)) as im:
            if im.format not in ('JPEG','PNG','WEBP') or im.width*im.height>20000000:
                raise ValueError('Chỉ nhận JPG, PNG, WebP tối đa 20 megapixel.')
            im=ImageOps.exif_transpose(im).convert('RGBA')
            im.thumbnail((1600,1600))
            out=BytesIO();im.save(out,'WEBP',quality=88)
    except (OSError,Image.DecompressionBombError,UnidentifiedImageError):
        raise ValueError('Ảnh không hợp lệ.')
    folder=Path(current_app.static_folder)/'uploads/products/managed'
    path=folder/(uuid4().hex+'.webp')
    try:
        folder.mkdir(parents=True,exist_ok=True);path.write_bytes(out.getvalue())
    except OSError:
        path.unlink(missing_ok=True);raise ValueError('Không thể lưu ảnh sản phẩm.')
    return url_for('static',filename='uploads/products/managed/'+path.name),path

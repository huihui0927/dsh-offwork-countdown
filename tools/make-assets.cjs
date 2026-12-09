// 生成插件用的角色贴图：520px 高、WebP（带透明），另存一份 PNG 便于预览
const sharp = require('C:/Users/ThinkPad/.dsh/profiles/desktop/node_modules/sharp')
const fs = require('node:fs')
const path = require('node:path')

async function main() {
  const src = 'tools/pet-front3.png'
  const dir = 'src'
  fs.mkdirSync(dir, { recursive: true })
  const webp = path.join(dir, 'pet.webp')
  await sharp(src).resize({ height: 520, kernel: 'lanczos3' }).webp({ quality: 90, alphaQuality: 100 }).toFile(webp)
  const png = path.join(dir, 'pet.png')
  await sharp(src).resize({ height: 520, kernel: 'lanczos3' }).png({ compressionLevel: 9 }).toFile(png)
  for (const f of [webp, png]) {
    const st = fs.statSync(f)
    console.log(f, (st.size / 1024).toFixed(1) + ' KB')
  }
  // 芯片/头像用：脸部特写
  const face = path.join(dir, 'face.webp')
  const meta = await sharp(src).metadata()
  const side = Math.round(meta.width * 0.8)
  await sharp(src)
    .extract({ left: Math.round((meta.width - side) / 2), top: Math.round(meta.height * 0.015), width: side, height: side })
    .resize({ width: 240, height: 240, fit: 'cover' })
    .webp({ quality: 92 })
    .toFile(face)
  console.log(face, (fs.statSync(face).size / 1024).toFixed(1) + ' KB')
}

main().catch((e) => { console.error(e); process.exit(1) })

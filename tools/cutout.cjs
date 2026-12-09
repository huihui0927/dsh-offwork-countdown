// 从角色三视图参考图中裁出单个视图并抠掉白底，输出透明 PNG。
// 用法: node cutout.cjs <src> <x> <y> <w> <h> <out> [height]
const path = require('node:path')
const sharp = require('C:/Users/ThinkPad/.dsh/profiles/desktop/node_modules/sharp')

async function main() {
  const [, , src, xs, ys, ws, hs, outPath, heightArg] = process.argv
  const x = Number(xs), y = Number(ys), w = Number(ws), h = Number(hs)
  const targetH = Number(heightArg || 620)

  const { data, info } = await sharp(src)
    .ensureAlpha()
    .extract({ left: x, top: y, width: w, height: h })
    .raw()
    .toBuffer({ resolveWithObject: true })

  const W = info.width, H = info.height
  const buf = Buffer.from(data)
  const nearWhite = (i) => {
    const r = buf[i], g = buf[i + 1], b = buf[i + 2]
    const mn = Math.min(r, g, b), mx = Math.max(r, g, b)
    return mn >= 232 && mx - mn <= 14
  }

  // 从四边泛洪，只吃掉与边框连通的浅色背景，保留围裙/袜子的内部白色
  const mask = new Uint8Array(W * H)
  const stack = []
  for (let i = 0; i < W; i++) { stack.push(i); stack.push((H - 1) * W + i) }
  for (let j = 0; j < H; j++) { stack.push(j * W); stack.push(j * W + W - 1) }
  while (stack.length) {
    const p = stack.pop()
    if (mask[p]) continue
    const i = p * 4
    if (!nearWhite(i)) continue
    mask[p] = 1
    const px = p % W, py = (p - px) / W
    if (px > 0) stack.push(p - 1)
    if (px < W - 1) stack.push(p + 1)
    if (py > 0) stack.push(p - W)
    if (py < H - 1) stack.push(p + W)
  }

  // 羽化背景边缘：对 alpha 做 3x3 邻域平均，避免锯齿
  const alpha = new Float32Array(W * H)
  for (let p = 0; p < W * H; p++) alpha[p] = mask[p] ? 0 : 255
  const out = new Float32Array(W * H)
  for (let py = 0; py < H; py++) {
    for (let px = 0; px < W; px++) {
      let sum = 0, n = 0
      for (let dy = -1; dy <= 1; dy++) {
        const yy = py + dy
        if (yy < 0 || yy >= H) continue
        for (let dx = -1; dx <= 1; dx++) {
          const xx = px + dx
          if (xx < 0 || xx >= W) continue
          sum += alpha[yy * W + xx]; n++
        }
      }
      out[py * W + px] = sum / n
    }
  }

  for (let p = 0; p < W * H; p++) {
    const a = out[p] / 255
    const i = p * 4
    if (a <= 0.004) { buf[i + 3] = 0; continue }
    // 反预乘白：把半透明边缘从白色背景里解混，去掉灰边
    for (let c = 0; c < 3; c++) {
      const v = (buf[i + c] - 255 * (1 - a)) / a
      buf[i + c] = Math.max(0, Math.min(255, Math.round(v)))
    }
    buf[i + 3] = Math.round(a * 255)
  }

  await sharp(buf, { raw: { width: W, height: H, channels: 4 } })
    .resize({ height: targetH, kernel: 'lanczos3' })
    .trim({ threshold: 2 })
    .png({ compressionLevel: 9 })
    .toFile(outPath)

  const meta = await sharp(outPath).metadata()
  console.log(JSON.stringify({ out: outPath, width: meta.width, height: meta.height }))
}

main().catch((e) => { console.error(e); process.exit(1) })

// 构建：把 core.js + glue.js + 内联贴图组装成 dist/client.js
const fs = require('node:fs')
const path = require('node:path')

const root = path.join(__dirname, '..')
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8')

const core = read('src/core.js')
const glue = read('src/glue.js')
const pet = fs.readFileSync(path.join(root, 'src/pet.webp')).toString('base64')
const face = fs.readFileSync(path.join(root, 'src/face.webp')).toString('base64')

const filledCore = core
  .replace("'__PET_URI__'", "'data:image/webp;base64," + pet + "'")
  .replace("'__FACE_URI__'", "'data:image/webp;base64," + face + "'")

const client = `/* dsh-offwork-countdown 0.2.0 — built by tools/build.cjs */
window.__ModuleLoader__.load({
  id: 'dsh-offwork-countdown',
  factory(require) {
${filledCore}
${glue}
  },
})
`

fs.mkdirSync(path.join(root, 'dist'), { recursive: true })
fs.writeFileSync(path.join(root, 'dist/client.js'), client)
fs.writeFileSync(path.join(root, 'dist/core.preview.js'), filledCore)
const size = fs.statSync(path.join(root, 'dist/client.js')).size
console.log('dist/client.js', (size / 1024).toFixed(1) + ' KB')

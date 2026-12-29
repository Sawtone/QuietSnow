# QuietSnow 桌宠包规范（SnowPet Pack Spec v1.0）

QuietSnow 原生兼容 **两类社区桌宠包格式**，支持在菜单栏 **「清雪小宠 → 导入 DIY 宠物包…」** 中直接选择文件夹或 `.zip` / `.snowpet` 压缩包一键导入（安装到 `~/Library/Application Support/QuietSnow/Pets/`），并自动发现本机已安装的 `~/.codex/pets/` 与 `~/.petdex/pets/` 社区桌宠！

---

## 格式一：QuietSnow 冬日桌宠包（推荐，支持完整冬日待机微动作）

目录结构只需两个文件：
```text
my-winter-pet/
├── pet.json
└── spritesheet.png   # 支持 .png / .webp，透明背景均匀网格
```

### `pet.json` 示例
```json
{
  "schemaVersion": "1.0",
  "id": "my-winter-pet",
  "displayName": "我的冬日小宠",
  "author": "你的名字",
  "description": "一句话介绍你的小宠",
  "spritesheet": "spritesheet.png",
  "columns": 4,
  "rows": 6,
  "displaySize": [58, 58],
  "pixelated": true,
  "facing": "right",
  "animations": {
    "idle":    { "row": 0, "frames": 4, "fps": 4 },
    "stretch": { "row": 1, "frames": 4, "fps": 4 },
    "read":    { "row": 2, "frames": 4, "fps": 4 },
    "puff":    { "row": 3, "frames": 4, "fps": 4 },
    "clear":   { "row": 4, "frames": 4, "fps": 10 },
    "happy":   { "row": 5, "frames": 4, "fps": 6 }
  }
}
```

### 动画槽位说明
| 槽位名 | 触发时机 | 是否必需 | 备注 |
| :--- | :--- | :---: | :--- |
| `idle` | 默认安静待机呼吸/眨眼 | 必需 | 其余未提供的动作自动回退到 `idle` |
| `stretch` | 待机随机微动作：伸懒腰 | 可选 | — |
| `read` | 待机随机微动作：壁炉/暖灯看书 | 可选 | — |
| `puff` | 待机随机微动作：哈白气取暖 | 可选 | — |
| `clear` | 点击后向右跑动清雪 | 推荐 | 返程若无 `clear-left` 则自动水平镜像 |
| `clear-left` | 返程向左跑动清雪 | 可选 | 适合左右不对称形象 |
| `happy` | 清雪完成后回到左下角庆祝 | 可选 | — |

### 绘制与导出建议（Aseprite / 像素画工具）
* 单格推荐正方形（如 `32×32`、`64×64` 或 `192×192`），所有帧底部对齐同一地平线，默认朝向向右（`"facing": "right"`）；
* 导出为透明背景 PNG 或 WebP，`pixelated: true` 会自动以最近邻采样保持像素锐利不发虚；
* `displaySize` 建议设置在 `[44, 44]` 到 `[68, 68]` pt 之间，小巧精致不挡工作区。

---

## 格式二：直接兼容 Codex Pets / Petdex 社区包

任何符合 Codex Pets / Petdex 规范的桌宠目录（`pet.json` + `spritesheet.webp` / `.png`，如 8×9 或 8×11 网格）都可**零修改直接导入**，QuietSnow 会自动映射其动作行：
* `idle` → 待机；
* `waiting` / `review` / `waving` → 轮换温馨待机动作；
* `running-right` / `running-left` → 往返跑圈清雪；
* `jumping` → 清雪收工庆祝。

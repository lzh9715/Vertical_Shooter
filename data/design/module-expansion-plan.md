# 法术模块扩展日计划：稀有度、条件过滤与轨迹模块

## 今日目标

在不破坏现有 79 条 P1 / 49 条 P2 回归测试的前提下，把法术模块从“按 EffectType 硬编码的单层扩展”推进到：

```text
数据定义的模块分类
+ 通用属性/效果描述
+ 适用条件过滤
+ 稀有度获取权重
+ 可组合的运动模式
```

并在当天交付一条可运行、可调试、可测试的垂直切片：

```text
1. 稀有度进入模块数据与商店抽取
2. 两个条件型专属模块
3. 轨迹模块：环绕
4. 轨迹模块：往返/正弦作为第二优先级
5. 对应表格、数据资源、调试场景和回归测试
```

## 非目标

今天暂不做：

- 行为树或通用 AI 编辑器
- 所有现有模块的完整数据化重写
- 所有射弹基础属性都变成模块（先选有代表性的属性和轨迹）
- 新的美术贴图
- Boss、Act 2、存档结构改动
- 上下登场 / MoveZigzag 方向支持

## 当前系统的边界

### 已具备

- `ItemDefinition` 已有：
  - `rarity`
  - `tags`
  - `effect_type`
  - `effect_value`
  - `compatibility_group`
  - `stack_limit`
  - `inherit_to_copy`
  - `is_copy_module`
  - `damage_falloff` / `damage_floor`
- 模块数据已存为 `data/spell_modules/*.tres`
- 射弹攻击卡数据已存为 `data/projectiles/*.tres`
- `Player._block_modifiers()` / `_apply_module_effects()` 已有法术块级模块聚合
- `Bullet` 已支持：
  - 直线
  - 追踪
  - 弹射 / 折射
  - 回旋复制
  - 加速 / 减速
  - 穿透 / 爆炸 / 触发链
- 商店已经按法术块抽取卡牌，但卡牌稀有度没有参与抽样

### 需要补齐

1. 模块没有分类、作用属性、操作类型、适用条件字段
2. 稀有度只对装备实例生效，法术卡的商店抽取仍是等概率
3. `Bullet.gd` 没有环绕、往返、正弦等运动状态
4. 模块无法根据射弹标签或基础属性做条件过滤
5. 多个运动模块没有统一冲突/优先级规则

# 一、模块分类

新增模块分类字段，避免所有模块都只靠 EffectType 区分。

建议枚举：

```text
STAT          数值修饰
MOTION        运动/轨迹
HIT           命中/碰撞规则
ON_HIT        命中后效果
LIFECYCLE     消失/生命周期
COUNT         数量/施法数量
MANA          法力资源
CONDITIONAL   条件型/专属模块
```

分类用于：

- 表格分组
- UI 标签
- 兼容性校验
- 调试筛选
- 后续生成器按类别选择字段

## 数据字段

`ItemDefinition` 扩展：

```gdscript
@export var module_category: StringName = &""
@export var target_attribute: StringName = &""
@export var operation: StringName = &"ADD"
@export var applies_to_tags: Array[StringName] = []
@export var applies_to_projectile_ids: Array[StringName] = []
@export var condition_kind: StringName = &"NONE"
@export var condition_value: float = 0.0
@export var roll_weight := 1.0
@export var min_act := 1
```

第一版允许新增专用效果字段，但必须先有通用的 `module_category`、`target_attribute`、`operation` 和条件字段。

`operation` 只允许固定枚举：

```text
ADD
MUL
SET
MIN
MAX
MODE
```

不允许在数据表里写自由脚本表达式。

# 二、条件型专属模块

## 判定时使用的值

条件始终以攻击卡/射弹的基础值判定，不使用已经被其他模块修改后的最终值，避免模块顺序改变条件结果。

判定顺序：

```text
攻击卡基础属性
→ 检查条件是否适用
→ 收集适配模块
→ 聚合修改
→ 计算最终 effect
```

## 条件类型

第一版仅需要：

```text
NONE
TAG
PROJECTILE_ID
STAT_LT
STAT_GT
STAT_LE
STAT_GE
BASE_SPEED_LT
BASE_LIFETIME_LT
```

先实现少量可测试条件，不追求完整表达式系统。

## 两个示例

### 1. module_slow_compensation（慢弹补偿）

```text
名称：慢弹补偿
分类：CONDITIONAL
条件：基础速度 < 300
效果：射弹速度 +120
稀有度：稀有
最大叠加：1
```

目的：只补短射弹的短板，不成为全射弹通用加速。

### 2. module_short_life_compensation（短寿补偿）

```text
名称：短寿补偿
分类：CONDITIONAL
条件：基础寿命 < 2.0秒
效果：射弹寿命 +1.5秒
稀有度：稀有
最大叠加：1
```

目的：让接近消失的射弹获得更长的有效飞行窗口，但不影响普通长寿命射弹。

适用范围判断：

```text
applies_to_tags:
  可选，例如 "slow" / "trigger" / "short_life"

applies_to_projectile_ids:
  可选，例如 projectile_stone
```

## 专属模块的稀有度原则

```text
通用且泛用的强模块：史诗/传说
窄适用条件、只修复特定射弹短板：普通～稀有
```

专属不等于传说。稀有度按照：

```text
强度 × 泛用度 × 构建必需度
```

综合分配，不简单按名字稀有。

# 三、稀有度与商店抽取

## 当前问题

`ShopSession._make_offer()` 对非卡牌装备会调用：

```text
ItemCatalog.roll_rarity(luck)
```

但法术卡直接使用 `definition.base_price`，没有根据卡牌稀有度筛选或加权。

## 目标

新增卡牌/模块的稀有度抽取：

```text
1. 按 Global rarity 权重抽取一个稀有度
2. 在池中筛选该稀有度的模块
3. 按 roll_weight 在该稀有度内二次抽取
4. 目标稀有度池为空时，向下回退到低稀有度
```

建议全局权重先沿用现有装备逻辑的量级，保证系统观感统一：

```text
普通 40
稀有 30
史诗 20
传说 10
```

幸运值继续影响稀有度，使用 `ItemCatalog` 现有的递减收益逻辑。

## 数据字段

模块表新增：

```text
稀有度
抽取权重
最低出现Act
```

`ItemDefinition` 已有 `rarity`，不需要新 enum。

## 稀有度初始分配

### 普通

```text
module_damage
module_accelerate
module_decelerate
module_lifetime_up
module_lifetime_down
module_inject
module_discount
module_pierce_1
```

### 稀有

```text
module_homing
module_bounce
module_refract
module_explosion
module_pierce_2
module_slow_compensation
module_short_life_compensation
module_sine
```

### 史诗

```text
module_return
module_pierce_3
module_orbit
module_boomerang
module_trigger（未来）
module_delay（未来）
```

### 传说

今天先不把现有模块放进传说。  
传说保留给未来“改变全局规则”的模块，而不是简单堆数值。

## 价格

`base_price` 继续作为基础价格锚点。  
建议后续增加稀有度价格修正：

```text
普通 ×1.0
稀有 ×1.3
史诗 ×1.7
传说 ×2.3
```

价格只作为获取成本，不替代效果/叠加/互斥平衡。

# 四、轨迹模块

## 运动模式

当前 `Bullet.gd` 的运动逻辑需要新增显式运动模式：

```text
MOTION_STRAIGHT
MOTION_HOMING
MOTION_BOUNCE / REFRACT
MOTION_ORBIT
MOTION_BOOMERANG
MOTION_SINE
```

新增字段：

```text
motion_mode
orbit_radius
orbit_angular_speed
orbit_start_angle
orbit_follow_player
orbit_duration
boomerang_out_time
boomerang_return_speed_scale
sine_amplitude
sine_frequency
sine_phase
```

## 1. module_orbit（环绕模块）

```text
名称：环绕模块
分类：MOTION
稀有度：史诗
最大叠加：1
环绕中心：玩家
半径：180
角速度：120°/秒
是否跟随玩家：是
持续时间：使用射弹自身寿命
```

效果：

- 发射后不直线飞行，改为以玩家为圆心旋转
- 玩家移动时圆心跟随玩家
- 保留伤害、穿透、爆炸、触发等命中效果
- 寿命结束后按原有消失规则处理

### 兼容性

建议运动模式互斥组：

```text
MOTION_MODE
```

第一版明确：

```text
ORBIT 与 HOMING / BOOMERANG / SINE / BOUNCE / REFRACT 不兼容
ORBIT 可与 PIERCE / EXPLOSION / trigger / DAMAGE / LIFETIME 共存
ORBIT 第一版不继承到 RETURN 复制体
```

不能允许两个模块同时修改射弹位置/方向，否则会出现运动逻辑打架。

## 2. module_boomerang（往返模块）

```text
名称：往返模块
分类：MOTION
稀有度：史诗
最大叠加：1
出手时间：0.8秒
返回速度：基础速度 × 1.2
返回目标：玩家
```

流程：

```text
沿发射方向直飞 out_time
→ 掉头返回玩家
→ 到玩家附近或寿命结束消失
```

与现有 `module_return（回旋复制）` 区分：

```text
module_return = 消失时复制一个新弹
module_boomerang = 原弹掉头返回，不复制
```

## 3. module_sine（正弦模块）

```text
名称：正弦模块
分类：MOTION
稀有度：稀有
最大叠加：1
振幅：100
频率：1.5
```

流程：

```text
沿原方向前进
同时沿垂直方向做正弦偏移
```

用于增加弹道变化，但保留中心前进方向。

# 五、实现顺序

## Phase 0：冻结协议（20～30分钟）

- 写模块分类与数据字段
- 更新 `data/design/法术模块表.xlsx`
- 写明运动模式互斥与条件判定顺序
- 不在代码里添加临时 magic number

## Phase 1：数据与稀有度（60～90分钟）

- `ItemDefinition` 增加分类/条件/权重字段
- 给现有 `data/spell_modules/*.tres` 补稀有度
- 商店按稀有度 + roll_weight 抽卡
- 稀有度显示：卡牌名称/边框/提示
- 保留现有装备稀有度逻辑不变

## Phase 2：条件过滤（45～60分钟）

- `Player` 根据攻击卡基础值判断模块是否适用
- 新增慢弹补偿、短寿补偿两个模块
- 表驱动配置
- 验证条件判定使用基础值，不使用已修改值
- 验证不适用模块不会消耗/生效

## Phase 3：环绕运动（60～90分钟）

- `Bullet` 增加 `MOTION_ORBIT`
- 以玩家为圆心
- 跟随玩家移动
- 命中/穿透/爆炸/触发链保留
- 运动模式兼容性
- 新增 `module_orbit`

## Phase 4：往返 / 正弦（90～120分钟，第二优先级）

- `MOTION_BOOMERANG`
- `MOTION_SINE`
- 与环绕/追踪/弹射/折射的互斥和测试
- 若时间不足，优先保留环绕并完成测试；往返/正弦可以延后，不在未完成时混入主分支

## Phase 5：调试与验证（60分钟）

- 新增 `debug/ModuleMotionTest.tscn`
  - 切换环绕/往返/正弦
  - 显示模块适用条件
  - 显示当前运动模式
- 更新 `data/design/法术模块表.xlsx`
- 运行 P1/P2
- 新增 P3 回归测试

# 六、验收标准

## 已有功能不回归

```text
P1 79 assertions passed
P2 49 assertions passed
Battle / BackpackTest / Gallery / 现有敌人测试场景 OK
```

## 稀有度

- 模块 `.tres` 可以设置 `rarity`
- 商店不再等概率抽所有法术卡
- 幸运值会改变稀有度概率
- 稀有度池为空时不会抽不到卡
- 普通/稀有/史诗分配可复查

## 条件模块

- 慢速弹只对基础速度 < 300 的射弹生效
- 短寿命弹只对基础寿命 < 2.0 的射弹生效
- 不适用时模块不会改变 effect
- 条件判定使用基础值
- 日志/调试可显示“模块是否适用”

## 运动模块

- 环绕射弹围绕玩家旋转
- 玩家移动时环绕中心跟随
- 环绕期间命中敌人、穿透、爆炸正常
- 已禁用运动模块之间不能同时装备
- 往返射弹结束后不会无限循环
- 正弦轨迹可预测、不会出屏后继续运行
- 寿命/回旋/复制边界行为明确

# 七、风险与决策点

## 1. 不要今天一次性重写所有模块

现有 `HOMING / PIERCE / BOUNCE / REFRACT / RETURN / EXPLOSION` 的实现稳定。  
先把新分类/条件/稀有度加上，新运动模式单独实现；旧模块迁移到统一 executor 可以放到下一天。

## 2. 运动模式优先级必须先定

必须固定：

```text
ORBIT vs HOMING
ORBIT vs BOUNCE/REFRACT
ORBIT vs RETURN copy
BOOMERANG vs HOMING
SINE vs BOUNCE/REFRACT
```

否则 `Bullet` 会同时有多个 `is_*` 状态，位置和 rotation 互相覆盖。

## 3. 环绕不沿用直线速度

环绕不能使用 `speed * delta` 的直线移动逻辑。  
速度相关模块是否允许与环绕共存，必须在明天开始前固定；建议第一版互斥或明确无效。

## 4. 专属条件不要变成脚本语言

条件只支持固定枚举和数值参数，不在数据表写表达式字符串。  
需要新条件时新增专用 condition 类型和测试。

## 5. 自动测试优先于截图

今天结束前必须有可重复的脚本测试：

- 轨迹位置断言
- 条件适用断言
- 稀有度分布 smoke test
- 旧测试全绿

# 八、今日交付清单

## 必交

- [ ] `ItemDefinition` 模块分类/条件/稀有度字段
- [ ] `data/design/法术模块表.xlsx` 新增列与现有模块稀有度
- [ ] `ShopSession` 稀有度加权抽取
- [ ] 慢弹补偿模块
- [ ] 短寿补偿模块
- [ ] 环绕模块
- [ ] 新增模块 `.tres`
- [ ] `debug/ModuleMotionTest.tscn`
- [ ] P3 回归测试
- [ ] P1/P2 全绿

## 时间允许再做

- [ ] 往返模块
- [ ] 正弦模块
- [ ] 模块分类在 UI 中的标签
- [ ] 稀有度卡牌边框
- [ ] 现有的所有旧模块迁移到统一属性修改器

## 完成定义

```text
模块表可以表达分类、条件、稀有度
代码可以按字段抽取和过滤模块
至少一个条件模块和一个轨迹模块可运行
所有既有回归测试保持通过
通过一份可检查的调试场景观察轨迹
```

## 今日实现状态（已编码，待手动验收后提交）

- [x] 模块分类、条件、稀有度、运动标签字段
- [x] 法术模块表新增分类/稀有度/条件列
- [x] 商店稀有度加权抽取
- [x] 慢弹补偿 / 短寿补偿
- [x] 环绕模块（半径180；线速度=射弹速度，可被加速/减速调整）
- [x] 往返模块（出手0.8秒、返回速度×1.2）
- [x] 正弦模块（振幅100、频率1.5）
- [x] P3 回归测试（39条）
- [x] 测试射弹场景背包调试工具箱：搜索、添加1张、删除1张
  - 默认背包只放旧有卡牌，新模块不自动塞入
- [x] 主运动模式互斥；追踪 + 弹射/折射仍允许；追踪 + 加速/减速仍允许

## 建议的提交方式

- 今天工作完成后创建一个功能分支并提交
- 目录：`feat/module-framework-and-orbit`
- PR 说明包含：
  - 数据协议变化
  - 新模块列表
  - 稀有度分配
  - 测试结果
  - 已知限制（往返/正弦若未完成）


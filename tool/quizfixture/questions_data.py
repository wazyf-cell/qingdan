# -*- coding: utf-8 -*-
"""题库测试题数据：按超星「推荐格式」批量导入的题目定义。

每道普通题是一个 dict：
    t    题型名（单选/多选/判断/填空/简答/名词解释…）
    s    题干（图片题在题干里写「如图」）
    o    选项列表，可为空
    a    答案
    d    难易度
    n    答案解析
    img  配图文件名（可省略）

复合题（阅读理解 / 共用选项题 / 选词填空）用 {"raw": "{{…}}"} 整块给出，
题目之间用空行分隔，小题各自带题号。
"""

# ---------------------------------------------------------------- 语文/文学
LANGUAGE = [
    dict(t="单选题", s="下列作家中，不属于「唐宋八大家」的是（   ）",
         o=["韩愈", "柳宗元", "苏轼", "杜甫"], a="D", d="易",
         n="唐宋八大家为韩愈、柳宗元、欧阳修、苏洵、苏轼、苏辙、王安石、曾巩；杜甫是唐代诗人，不在其中。"),
    dict(t="多选题", s="下列作品中属于「四书」的有（   ）",
         o=["《大学》", "《中庸》", "《论语》", "《孟子》", "《诗经》"],
         a="A，B，C，D", d="中",
         n="四书指《大学》《中庸》《论语》《孟子》；《诗经》属于五经。"),
    dict(t="判断题", s="「落霞与孤鹜齐飞，秋水共长天一色」出自王勃的《滕王阁序》。",
         o=[], a="对", d="易", n="该句为《滕王阁序》名句。"),
    dict(t="填空题", s="《诗经》按音乐分为风、雅、______三部分。",
         o=[], a="颂", d="易", n="风、雅、颂是《诗经》按音乐划分的三个类别。"),
    dict(t="名词解释", s="赋比兴",
         o=[], a="赋、比、兴是《诗经》的三种表现手法：赋是铺陈直叙；比是打比方；兴是先言他物以引出所咏之词。",
         d="中", n="三种手法常合并记忆，注意「比」与「兴」的区别在于是否直接设喻。"),
]

# ---------------------------------------------------------------- 数学
MATH = [
    dict(t="单选题", s="直角三角形的两条直角边分别为 3 和 4，则斜边长为（   ）",
         o=["5", "6", "7", "√7"], a="A", d="易",
         n="由勾股定理，斜边 = √(3²+4²) = 5。"),
    dict(t="单选题", s="如图，在 Rt△ABC 中，∠C = 90°，AC = 6，BC = 8，则 AB 的长为（   ）",
         o=["10", "12", "14", "√28"], a="A", d="易",
         n="AB = √(6²+8²) = 10。", img="fig1_right_triangle.png"),
    dict(t="多选题", s="下列各数中，是无理数的有（   ）",
         o=["√2", "π", "22/7", "0.1010010001…（相邻两个 1 之间 0 的个数逐次加 1）"],
         a="A，B，D", d="中",
         n="22/7 是分数，属于有理数；无限不循环小数为无理数。"),
    dict(t="填空题", s="抛物线 y = x² − 4x + 3 的顶点坐标是______，对称轴是______。",
         o=[], a="(2, -1)；x = 2", d="中",
         n="配方得 y = (x−2)² − 1，顶点 (2, −1)，对称轴 x = 2。"),
    dict(t="单选题", s="如图是二次函数 y = ax² + bx + c 的图象，下列结论正确的是（   ）",
         o=["a < 0", "b² − 4ac < 0", "图象经过点 (0, −1)", "图象与 x 轴有两个交点"],
         a="D", d="难",
         n="开口向上故 a > 0；与 x 轴有两个交点故 b² − 4ac > 0；图象过原点，不含 (0, −1)。",
         img="fig4_parabola.png"),
    dict(t="多选题", s="已知集合 A = {1, 2, 3}，B = {2, 3, 4}，则下列结论正确的有（   ）",
         o=["A ∩ B = {2, 3}", "A ∪ B = {1, 2, 3, 4}", "A ⊆ B", "B ∖ A = {4}"],
         a="A，B，D", d="中",
         n="1 ∈ A 但 1 ∉ B，故 A 不是 B 的子集；B ∖ A 取 B 中不在 A 的元素，只有 4。"),
    dict(t="判断题", s="两个无理数的和一定是无理数。",
         o=[], a="错", d="中",
         n="√2 + (−√2) = 0，是有理数，故命题不成立。"),
    dict(t="简答题", s="写出一元二次方程 ax² + bx + c = 0（a ≠ 0）的根的判别式，并说明它如何决定实数根的个数。",
         o=[], a="判别式 Δ = b² − 4ac。Δ > 0 时有两个不相等的实数根；Δ = 0 时有两个相等的实数根；Δ < 0 时没有实数根。",
         d="中", n="注意判别式只判断实数根情况，不涉及复数根。"),
    dict(t="单选题", s="如图，集合 A、B 的关系用韦恩图表示，阴影部分表示的是（   ）",
         o=["A ∩ B", "A ∪ B", "A ∖ B", "B ∖ A"], a="A", d="易",
         n="阴影为两圆的公共部分，即交集 A ∩ B。", img="fig6_venn.png"),
    dict(t="单选题", s="如图是某班 5 名同学的数学成绩条形图，这 5 个成绩的中位数是（   ）",
         o=["70", "75", "80", "90"], a="C", d="中",
         n="5 个数据为 60、70、80、90、100，按大小排列后第 3 个即中位数 80。",
         img="fig2_bar.png"),
]

# ---------------------------------------------------------------- 英语
ENGLISH = [
    dict(t="单选题", s="The bridge ______ in 1998 and it is still in use today.",
         o=["was built", "built", "has built", "is building"], a="A", d="易",
         n="桥是被建造的，且时间为 1998 年，用一般过去时的被动语态。"),
    dict(t="判断题", s="句子「He suggested to go out for a walk.」的语法是正确的。",
         o=[], a="错", d="中",
         n="suggest 后接动名词，应为 He suggested going out for a walk."),
    dict(t="填空题", s="If I ______ (be) you, I would accept the offer.",
         o=[], a="were", d="中",
         n="与现在事实相反的虚拟语气，be 动词一律用 were。"),
    dict(t="多选题", s="Which of the following sentences are grammatically correct?",
         o=["Neither of the answers is right.", "Each of the students have a book.",
            "The number of students is increasing.", "A number of students are absent today."],
         a="A，C，D", d="难",
         n="B 错：each of + 复数名词作主语时谓语用单数，应为 has。"),
    dict(raw="""{{【阅读理解】Read the following passage and answer the questions.
Most people believe that eight hours of sleep is the key to good health. A recent study, however, suggests that what matters more is keeping a regular schedule. Researchers followed 2,000 adults for three years and recorded when they went to bed and when they woke up. Those whose sleep timing changed by more than an hour from night to night were 30 percent more likely to report poor concentration at work. The study does not prove that irregular sleep causes these problems, but the pattern was strong even after the team controlled for total sleep time, age and exercise. The authors suggest that going to bed and getting up at roughly the same time may be as important as the number of hours slept.
知识点：英语阅读；细节理解
1. What is the main idea of the passage?  A
A. Regular sleep timing may be as important as sleep length.
B. Eight hours of sleep is enough for everyone.
C. Poor concentration is caused by too little sleep.
D. Exercise can improve the quality of sleep.
知识点：主旨大意
2. How long did the researchers follow the adults?  C
A. One year.
B. Two years.
C. Three years.
D. Eight years.
3. What can be inferred from the last sentence?  B
A. Sleep length should be reduced.
B. People should keep a steady sleep schedule.
C. The study has proved the cause of poor concentration.
D. Adults need less sleep than children.
}}"""),
]

# ---------------------------------------------------------------- 物理
PHYSICS = [
    dict(t="单选题", s="物体做匀速直线运动时，它所受的合力（   ）",
         o=["一定为零", "一定不为零", "可能为零", "方向与速度方向相同"], a="A", d="易",
         n="匀速直线运动是平衡状态，合力为零。"),
    dict(t="单选题", s="如图，电阻 R1 = 2Ω 与 R2 = 4Ω 串联接在 6V 电源上，电路中的电流为（   ）",
         o=["0.5A", "1A", "1.5A", "2A"], a="B", d="中",
         n="串联总电阻 6Ω，I = U / R = 6V / 6Ω = 1A。", img="fig3_circuit.png"),
    dict(t="多选题", s="下列属于国际单位制基本单位的有（   ）",
         o=["米", "千克", "牛顿", "秒", "安培"], a="A，B，D，E", d="中",
         n="牛顿是导出单位（kg·m/s²），不是基本单位。"),
    dict(t="填空题", s="光在真空中的传播速度约为______ m/s。",
         o=[], a="3×10^8", d="易", n="真空中光速 c ≈ 3.0×10⁸ m/s。"),
    dict(t="简答题", s="简述牛顿第一定律的内容。",
         o=[], a="一切物体在没有受到外力作用的时候，总保持静止状态或匀速直线运动状态。",
         d="易", n="又叫惯性定律，说明了力是改变物体运动状态的原因。"),
]

# ---------------------------------------------------------------- 化学
CHEMISTRY = [
    dict(t="单选题", s="如图为乙醇的结构式，乙醇的分子式为（   ）",
         o=["CH4O", "C2H6O", "C2H4O2", "C2H6O2"], a="B", d="中",
         n="CH3CH2OH 共 2 个 C、6 个 H、1 个 O，分子式 C2H6O。", img="fig5_ethanol.png"),
    dict(t="单选题", s="下列物质中属于纯净物的是（   ）",
         o=["空气", "盐酸", "蒸馏水", "食盐水"], a="C", d="易",
         n="蒸馏水只含 H2O 一种物质；空气、盐酸、食盐水都是混合物。"),
    dict(t="多选题", s="下列变化中属于化学变化的有（   ）",
         o=["铁生锈", "水结冰", "蜡烛燃烧", "酒精挥发"], a="A，C", d="易",
         n="有新物质生成的才是化学变化；水结冰、酒精挥发只是状态改变。"),
    dict(t="填空题", s="水的化学式为______，其相对分子质量为______。",
         o=[], a="H2O；18", d="易", n="H2O，1×2 + 16 = 18。"),
    dict(t="判断题", s="pH 值越小，溶液的酸性越强。",
         o=[], a="对", d="易", n="pH < 7 为酸性，数值越小酸性越强。"),
]

# ---------------------------------------------------------------- 生物
BIOLOGY = [
    dict(t="单选题", s="细胞中被称为「动力车间」的细胞器是（   ）",
         o=["核糖体", "线粒体", "叶绿体", "高尔基体"], a="B", d="易",
         n="线粒体是有氧呼吸的主要场所，为细胞提供能量。"),
    dict(t="多选题", s="下列属于人体免疫器官的有（   ）",
         o=["骨髓", "脾", "淋巴结", "胸腺"], a="A，B，C，D", d="中",
         n="骨髓、胸腺是中枢免疫器官，脾、淋巴结是外周免疫器官。"),
    dict(t="判断题", s="DNA 和 RNA 都是双螺旋结构。",
         o=[], a="错", d="中", n="DNA 通常为双螺旋，RNA 一般为单链。"),
    dict(t="填空题", s="光合作用的原料是二氧化碳和______，产物是有机物和______。",
         o=[], a="水；氧气", d="中",
         n="6CO2 + 6H2O →（光照、叶绿体）C6H12O6 + 6O2。"),
    dict(raw="""{{【共用选项题】以下各题共用同一组备选答案。
A.细胞膜
B.细胞核
C.线粒体
D.核糖体

1.细胞的控制中心是（   ） 答案：B
2.蛋白质合成的场所是（   ） 答案：D
知识点：细胞结构与功能
}}"""),
]

# ---------------------------------------------------------------- 历史
HISTORY = [
    dict(t="单选题", s="中国近代史上第一个不平等条约是（   ）",
         o=["《南京条约》", "《马关条约》", "《辛丑条约》", "《北京条约》"], a="A", d="易",
         n="1842 年《南京条约》，鸦片战争后签订。"),
    dict(t="多选题", s="下列属于第一次工业革命成果的有（   ）",
         o=["改良蒸汽机", "火车", "电灯", "珍妮纺纱机"], a="A，B，D", d="中",
         n="电灯属于第二次工业革命的成果。"),
    dict(t="判断题", s="秦始皇统一六国后以小篆作为标准字体统一了文字。",
         o=[], a="对", d="易", n="秦统一后「书同文」，以小篆为标准字体。"),
    dict(t="简答题", s="简述辛亥革命的历史意义。",
         o=[], a="辛亥革命推翻了清王朝的统治，结束了中国两千多年的君主专制制度，建立了中华民国，使民主共和观念深入人心；但它没有改变中国半殖民地半封建社会的性质。",
         d="中", n="答题要写出进步性与局限性的两面。"),
]

# ---------------------------------------------------------------- 地理
GEOGRAPHY = [
    dict(t="单选题", s="世界上面积最大的沙漠是（   ）",
         o=["撒哈拉沙漠", "塔克拉玛干沙漠", "戈壁沙漠", "阿拉伯沙漠"], a="A", d="易",
         n="撒哈拉沙漠约 900 万平方千米，是世界最大的热带沙漠。"),
    dict(t="判断题", s="长江是中国第一长河，也是世界第三长河。",
         o=[], a="对", d="易", n="长江全长约 6300 km，仅次于尼罗河与亚马孙河。"),
    dict(t="填空题", s="地球自转产生的地理现象有昼夜交替和______。",
         o=[], a="时差", d="中",
         n="自转还产生地转偏向力，但高中地理最常考的是昼夜交替与时差。"),
]

# ---------------------------------------------------------------- 计算机/网络
COMPUTER = [
    dict(t="单选题", s="在 Excel 中，公式 =SUM(A1:A5) 的功能是（   ）",
         o=["求平均值", "计数", "求和", "求最大值"], a="C", d="易",
         n="SUM 对区域内数值求和；求平均是 AVERAGE。"),
    dict(t="多选题", s="下列属于操作系统的有（   ）",
         o=["Windows", "Linux", "Word", "Android"], a="A，B，D", d="易",
         n="Word 是应用软件，不是操作系统。"),
    dict(t="判断题", s="HTTP 的默认端口是 80，HTTPS 的默认端口是 443。",
         o=[], a="对", d="易", n="HTTP 80 / HTTPS 443 是 IANA 分配的标准端口。"),
    dict(t="简答题", s="简述 TCP 与 UDP 的主要区别。",
         o=[], a="TCP 面向连接、可靠传输、按序到达，有流量控制和拥塞控制，开销较大，适合网页、文件传输；UDP 无连接、不保证可靠与顺序，开销小、时延低，适合音视频和实时游戏。",
         d="中", n="答题抓住「连接、可靠、开销、适用场景」四点。"),
    dict(t="名词解释", s="DNS",
         o=[], a="DNS（Domain Name System，域名系统）是把域名解析为 IP 地址的分布式命名系统，使用户可以用易记的域名访问网络服务。",
         d="中", n="核心是「域名 → IP」的分布式解析。"),
    dict(raw="""{{【选词填空】选词填空题，把最合适的词填到空格里；空格数与答案数相同。
Solar and wind are __1__ forms of energy. They are clean and can be used again and again. Using them also helps in __2__ air pollution.
A.renewable
B.reducing
C.electricity

1.A
2.B
}}"""),
]

# ---------------------------------------------------------------- 道德与法治
LAW = [
    dict(t="单选题", s="我国宪法规定，中华人民共和国的根本制度是（   ）",
         o=["人民代表大会制度", "社会主义制度", "民族区域自治制度", "基层群众自治制度"],
         a="B", d="中",
         n="社会主义制度是根本制度；人民代表大会制度是根本政治制度。"),
    dict(t="判断题", s="十六周岁以上的未成年人，以自己的劳动收入为主要生活来源的，视为完全民事行为能力人。",
         o=[], a="对", d="中",
         n="《民法典》第十八条第二款的规定，注意前提是「以自己劳动收入为主要生活来源」。"),
]

# 按科目顺序拼成一张卷子；复合题整块占一个题号。
QUESTIONS = (
    LANGUAGE + MATH + ENGLISH + PHYSICS + CHEMISTRY + BIOLOGY
    + HISTORY + GEOGRAPHY + COMPUTER + LAW
)

"""Author actual .tscn resources. Runtime scripts only operate saved nodes."""
from pathlib import Path
from PIL import Image
import json

ROOT = Path(__file__).resolve().parents[1]
def q(text): return json.dumps(text,ensure_ascii=False)
def write(path,text):
    p=ROOT/path;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(text,encoding='utf-8')

class Scene:
    def __init__(self): self.ext=[]; self.sub=[]; self.nodes=[]
    def resource(self,typ,path,id): self.ext.append(f'[ext_resource type="{typ}" path="res://{path}" id="{id}"]')
    def node(self,name,typ,parent=None,props='',instance=None):
        base=f'[node name="{name}"'
        if typ:base+=f' type="{typ}"'
        if parent is not None:base+=f' parent="{parent}"'
        if instance:base+=f' instance=ExtResource("{instance}")'
        self.nodes.append(base+']\n'+props)
    def save(self,path): write(path,'[gd_scene load_steps=%d format=3]\n\n'% (len(self.ext)+len(self.sub)+1)+'\n\n'.join(self.ext+self.sub+self.nodes)+'\n')

def rect(x,y,w,h): return f'offset_left = {float(x)}\noffset_top = {float(y)}\noffset_right = {float(x+w)}\noffset_bottom = {float(y+h)}\n'
def control(s,name,typ,parent,x,y,w,h,props=''):s.node(name,typ,parent,rect(x,y,w,h)+props)
def label(s,name,parent,text,x,y,w,h,size=20,color=None,center=False,wrap=False):
    p='mouse_filter = 2\ntext = '+q(text)+f'\ntheme_override_font_sizes/font_size = {size}\nvertical_alignment = 1\n'
    if wrap:p+='autowrap_mode = 2\n'
    if color:p+=f'theme_override_colors/font_color = Color({color})\n'
    if center:p+='horizontal_alignment = 1\n'
    control(s,name,'Label',parent,x,y,w,h,p)
def button(s,name,parent,text,x,y,w,h,props=''):
    control(s,name,'Button',parent,x,y,w,h,'text = '+q(text)+'\nmouse_default_cursor_shape = 2\n'+props)
def tex(s,name,parent,res,x,y,w,h):
    control(s,name,'TextureRect',parent,x,y,w,h,f'texture = ExtResource("{res}")\nexpand_mode = 1\nstretch_mode = 5\nmouse_filter = 2\n')

styles={
 'dark':('#252b31','#a68c56',1,14),
 'paper':('#f1deb4','#a88349',2,12),
 'inset':('#e1c99b','#c5a36a',1,8),
 'purple':('#504064','#c7a15b',2,8),
 'hover':('#675179','#e7ca82',2,8),
 'pressed':('#3c3251','#e7ca82',2,8),
 'disabled':('#aaa08b','#b9a27e',1,8),
 'transparent':('#00000000','#a68c5666',1,8),
}
def rgba(hexstr):
    h=hexstr.lstrip('#'); nums=[int(h[i:i+2],16)/255 for i in range(0,len(h),2)]
    if len(nums)==3:nums.append(1.0)
    return ', '.join(f'{n:.4f}' for n in nums)

theme='[gd_resource type="Theme" load_steps=10 format=3]\n\n[ext_resource type="FontFile" path="res://assets/fonts/town_ui.ttc" id="font"]\n\n'
for name,(bg,border,width,radius) in styles.items():
    theme+=f'[sub_resource type="StyleBoxFlat" id="{name}"]\nbg_color = Color({rgba(bg)})\nborder_color = Color({rgba(border)})\n'
    for d in ['left','top','right','bottom']:theme+=f'border_width_{d} = {width}\ncontent_margin_{d} = 12.0\n'
    for d in ['top_left','top_right','bottom_left','bottom_right']:theme+=f'corner_radius_{d} = {radius}\n'
    if name in ['dark','paper']:theme+='shadow_color = Color(0.08, 0.06, 0.04, 0.28)\nshadow_size = 8\nshadow_offset = Vector2(0, 4)\n'
    theme+='\n'
theme+='[resource]\ndefault_font = ExtResource("font")\ndefault_font_size = 20\nLabel/colors/font_color = Color(0.22, 0.18, 0.14, 1)\nButton/colors/font_color = Color(0.98, 0.91, 0.72, 1)\nButton/colors/font_hover_color = Color(1, 0.97, 0.86, 1)\nButton/colors/font_disabled_color = Color(0.37, 0.34, 0.29, 1)\nButton/font_sizes/font_size = 20\n'
for cls,sty in [('Panel','dark'),('PanelContainer','paper')]:theme+=f'{cls}/styles/panel = SubResource("{sty}")\n'
for key,value in [('normal','purple'),('hover','hover'),('pressed','pressed'),('focus','hover'),('disabled','disabled')]:theme+=f'Button/styles/{key} = SubResource("{value}")\n'
write('assets/town_theme.tres',theme)

sizes={'guild':(355,280),'manor':(310,230),'library':(295,250),'market':(290,225),'embassy':(275,210),'tavern':(280,215),'church':(295,255),'gate':(335,185),'dungeon':(185,90)}
names={'guild':'冒险者工会','manor':'领主府','library':'图书馆','market':'商人','embassy':'外交馆','tavern':'酒馆','church':'教堂','gate':'城门','dungeon':'地下城'}
for id,(width,height) in sizes.items():
    s=Scene();s.resource('Script','scripts/building.gd','script');s.resource('Theme','assets/town_theme.tres','theme')
    tiers=1 if id=='dungeon' else 4
    s.resource('Texture2D','assets/environment/Sprites/props/survey_stake.png','stake')
    for tier in range(1,tiers+1):s.resource('Texture2D',f'assets/buildings/{id}{"" if id=="dungeon" else "_"+str(tier)}.png',str(tier))
    s.sub.append('[sub_resource type="RectangleShape2D" id="hit"]\nsize = Vector2(%s, %s)'%(width*.92,height*.84))
    s.node(id.capitalize(),'Node2D',props=f'script = ExtResource("script")\nbuilding_id = "{id}"\nlevel = {1 if id=="dungeon" else 2}\ntexture_filter = 2\n')
    s.node('Selection','Polygon2D','.',f'visible = false\npolygon = PackedVector2Array({-width/2}, -22, {-width/2+15}, -42, {width/2-15}, -42, {width/2}, -22, {width/2-15}, 7, {-width/2+15}, 7)\ncolor = Color(1, 0.82, 0.35, 0.32)\n')
    for tier in range(1,tiers+1):
        path=f'assets/buildings/{id}{"" if id=="dungeon" else "_"+str(tier)}.png'
        tw,th=Image.open(ROOT/path).size
        factor=1 if id=='dungeon' else [.77,.86,.95,1][tier-1]
        scale=min(width*factor/tw,height*factor/th)
        s.node(f'Level{tier}','Sprite2D','.',f'visible = {str(tier==(1 if id=="dungeon" else 2)).lower()}\ntexture = ExtResource("{tier}")\noffset = Vector2(0, {-th/2})\nscale = Vector2({scale},{scale})\n')
    s.node('ConstructionLot','Node2D','.', 'visible = false\n')
    w=width*.8;h=height*.55
    s.node('Plot','Polygon2D','ConstructionLot',f'polygon = PackedVector2Array({-w/2}, {-h}, {w/2}, {-h}, {w/2}, 0, {-w/2}, 0)\ncolor = Color(0.22,0.27,0.12,0.12)\n')
    s.node('Outline','Line2D','ConstructionLot',f'points = PackedVector2Array({-w/2}, {-h}, {w/2}, {-h}, {w/2}, 0, {-w/2}, 0, {-w/2}, {-h})\nwidth = 2.0\ndefault_color = Color(0.89,0.8,0.54,0.8)\n')
    for j,(x,y) in enumerate([(-w/2,-h),(w/2,-h),(-w/2,0),(w/2,0)]):s.node(f'Stake{j}','Sprite2D','ConstructionLot',f'position = Vector2({x},{y-12})\ntexture = ExtResource("stake")\nscale = Vector2(0.18,0.28)\n')
    label(s,'Plus','ConstructionLot','＋',-30,-h*.85,60,54,38,'0.98, 0.91, 0.67, 0.9',True)
    label(s,'BuildHint','ConstructionLot','点击建造',-90,-h*.48,180,32,18,'0.98, 0.91, 0.67, 1',True)
    s.node('HitArea','Area2D','.', 'input_pickable = true\ncollision_layer = 1\ncollision_mask = 0\n')
    s.node('CollisionShape2D','CollisionShape2D','HitArea',f'position = Vector2(0,{-height*.42})\nshape = SubResource("hit")\n')
    plate_w = 200.0 if id=='gate' else width*.84
    plate_x = -plate_w/2 if id=='gate' else -width*.42
    plate_y = 6.0 if id=='dungeon' else 9.0
    plate_h = 26.0 if id=='dungeon' else 31.0
    control(s,'Nameplate','Panel','.',plate_x,plate_y,plate_w,plate_h,'theme = ExtResource("theme")\nmouse_filter = 2\n')
    label(s,'Text','Nameplate',names[id],0,-2.0 if id=='dungeon' else -1,plate_w,33,17,'0.96, 0.88, 0.68, 1',True)
    s.save(f'scenes/buildings/{id}.tscn')

# Every control, button, portrait slot and preview is serialized here.
s=Scene();s.resource('Theme','assets/town_theme.tres','theme')
for name,path in [('guild','buildings/guild_2'),('artisan','portraits/builder')]:s.resource('Texture2D','assets/'+path+'.png',name)
for i,name in enumerate(['healer','smith','ranger']):s.resource('Texture2D','assets/portraits/'+name+'.png','p'+str(i))
s.sub.append('[sub_resource type="StyleBoxFlat" id="paper"]\nbg_color = Color('+rgba('#f1deb4')+')\nborder_width_left = 3\nborder_width_top = 3\nborder_width_right = 3\nborder_width_bottom = 3\nborder_color = Color('+rgba('#b48c4f')+')\ncorner_radius_top_left = 18\ncorner_radius_top_right = 18\ncorner_radius_bottom_left = 18\ncorner_radius_bottom_right = 18\nshadow_size = 20\nshadow_color = Color(0.05,0.035,0.06,0.45)')
s.sub.append('[sub_resource type="StyleBoxFlat" id="inset"]\nbg_color = Color('+rgba('#e5cea4')+')\nborder_width_left = 1\nborder_width_top = 1\nborder_width_right = 1\nborder_width_bottom = 1\nborder_color = Color('+rgba('#bd9a66')+')\ncorner_radius_top_left = 10\ncorner_radius_top_right = 10\ncorner_radius_bottom_left = 10\ncorner_radius_bottom_right = 10')
INSET='theme_override_styles/panel = SubResource("inset")\n'
s.node('HUD','Control',props='layout_mode = 3\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\ngrow_horizontal = 2\ngrow_vertical = 2\nmouse_filter = 2\ntheme = ExtResource("theme")\n')

# ---------------------------------------------------------------- top bar
control(s,'TopBar','Panel','.',24,18,1552,82)
label(s,'Crest','TopBar','✧',18,2,62,74,54,'0.88, 0.72, 0.4, 1',True)
label(s,'TownName','TopBar','暮 星 镇',94,5,240,40,29,'0.98, 0.92, 0.76, 1')
label(s,'Subtitle','TopBar','M I S T H A V E N   /   城 镇 建 设',96,44,330,25,12,'0.68, 0.7, 0.66, 1')
label(s,'GoldIcon','TopBar','◆',555,14,48,50,32,'0.91, 0.72, 0.29, 1',True)
label(s,'Gold','TopBar','2,400',610,8,150,36,24,'0.98, 0.93, 0.78, 1')
label(s,'GoldCap','TopBar','金币',610,44,90,24,13,'0.68, 0.7, 0.66, 1')
label(s,'RosterCap','TopBar','冒险者编制',775,14,240,26,13,'0.68, 0.7, 0.66, 1')
label(s,'RosterValue','TopBar','0 / 4',775,36,240,34,24,'0.98, 0.93, 0.78, 1')
label(s,'Day','TopBar','晴  /  领地第 01 日',1272,12,250,28,18,'0.93, 0.85, 0.63, 1',True)
label(s,'SaveState','TopBar','●  已保存至本地',1272,43,250,24,13,'0.6, 0.75, 0.63, 1',True)

control(s,'Hint','Panel','.',28,883,360,99)
label(s,'HintEyebrow','Hint','T O W N   M A N A G E M E N T',22,9,325,24,11,'0.78, 0.67, 0.43, 1')
label(s,'HintTitle','Hint','让一座小镇，成为传奇。',22,32,325,31,21,'0.97, 0.91, 0.75, 1')
label(s,'HintText','Hint','点击建筑管理  ·  名册里点开冒险者详情',22,66,325,23,14,'0.72, 0.74, 0.68, 1')

control(s,'Quest','Panel','.',1210,891,362,91)
label(s,'QuestCaption','Quest','✧  领主手记',20,7,320,28,17,'0.87, 0.72, 0.45, 1')
label(s,'QuestText','Quest','领主府 Lv.2  ·  编制 8 人',20,41,330,33,17,'0.96, 0.89, 0.71, 1')

# ---------------------------------------------------------------- bottom bar
control(s,'BottomBar','Panel','.',24,1014,1552,59)
label(s,'StageCaption','BottomBar','城 镇 阶 段',22,4,126,27,16,'0.93, 0.83, 0.61, 1')
label(s,'StageHint','BottomBar','点击速览不同建设阶段',22,29,150,22,10,'0.65, 0.69, 0.65, 1')
for i,short in enumerate(['Ⅰ 营地','Ⅱ 城镇','Ⅲ 要塞','Ⅳ 王城']):
    button(s,f'Stage{i+1}','BottomBar',short,150+i*158,9,150,41,'theme_override_font_sizes/font_size = 16\ntoggle_mode = true\n')
button(s,'Overview','BottomBar','领地总览',800,9,140,41,'theme_override_font_sizes/font_size = 17\n')
button(s,'Night','BottomBar','夜晚守城',950,9,150,41,'theme_override_font_sizes/font_size = 17\n')
button(s,'Roster','BottomBar','冒险者管理',1110,9,160,41,'theme_override_font_sizes/font_size = 17\n')
button(s,'Help','BottomBar','?',1280,9,60,41,'theme_override_font_sizes/font_size = 20\n')

control(s,'Toast','Panel','.',470,112,660,51,'visible = false\nmouse_filter = 2\n')
label(s,'Text','Toast','',15,0,630,51,18,'0.99, 0.91, 0.68, 1',True)

# ---------------------------------------------------------------- modal shell
control(s,'Modal','Control','.',0,0,1600,1080,'visible = false\nmouse_filter = 0\n')
control(s,'Dimmer','ColorRect','Modal',0,0,1600,1080,'color = Color(0.07,0.08,0.11,0.65)\n')

# ---------------------------------------------------------------- building window
control(s,'Window','Panel','Modal',210,168,1180,730,'theme_override_styles/panel = SubResource("paper")\n')
label(s,'Flourish','Modal/Window','✧',26,10,54,68,42,'0.51,0.36,0.16,1',True)
label(s,'Title','Modal/Window','冒险者工会',92,15,760,44,30)
label(s,'Subtitle','Modal/Window','ADVENTURERS GUILD',94,60,830,25,12,'0.47,0.4,0.3,1')
button(s,'Close','Modal/Window','×',1098,24,53,51,'theme_override_font_sizes/font_size = 28\n')
for i,name in enumerate(['总览','建筑升级','冒险者名册']):
    button(s,['OverviewTab','UpgradeTab','FeatureTab'][i],'Modal/Window',name,26+i*376,99,362,46,'toggle_mode = true\n')
control(s,'Preview','Panel','Modal/Window',26,166,353,535,INSET)
label(s,'PreviewEyebrow','Modal/Window/Preview','城 镇 建 筑',20,13,310,25,13,'0.48,0.4,0.29,1',True)
tex(s,'BuildingArt','Modal/Window/Preview','guild',22,53,309,260)
label(s,'Level','Modal/Window/Preview','Lv.2  /  林间城镇',16,329,321,30,23,None,True)
label(s,'Description','Modal/Window/Preview','',22,383,309,140,17,None,False,True)
control(s,'Content','Control','Modal/Window',402,166,752,535)

control(s,'OverviewPage','Control','Modal/Window/Content',0,0,752,535)
label(s,'Heading','Modal/Window/Content/OverviewPage','在这里，开启新的故事。',8,5,730,44,26)
label(s,'Body','Modal/Window/Content/OverviewPage','',8,65,730,95,20,None,False,True)
control(s,'BenefitCard','Panel','Modal/Window/Content/OverviewPage',8,187,728,113,INSET)
label(s,'Caption','Modal/Window/Content/OverviewPage/BenefitCard','当前建筑效果',23,12,670,25,15,'0.48,0.4,0.3,1')
label(s,'Value','Modal/Window/Content/OverviewPage/BenefitCard','',23,45,670,48,28)
label(s,'Note','Modal/Window/Content/OverviewPage','',8,312,728,58,16,'0.48,0.4,0.3,1',False,True)
button(s,'GoUpgrade','Modal/Window/Content/OverviewPage','扩建这座建筑  →',8,430,728,52,'theme_override_font_sizes/font_size = 18\n')

control(s,'UpgradePage','Control','Modal/Window/Content',0,0,752,535,'visible = false\n')
label(s,'Heading','Modal/Window/Content/UpgradePage','为繁荣，添砖加瓦。',8,4,730,42,26)
for name,x in [('Before',8),('After',405)]:
    control(s,name,'Panel','Modal/Window/Content/UpgradePage',x,66,331,247,INSET)
    label(s,'Caption',f'Modal/Window/Content/UpgradePage/{name}','升级前建筑' if name=='Before' else '升级后建筑',10,6,311,30,16,None,True)
    tex(s,'Art',f'Modal/Window/Content/UpgradePage/{name}','guild',20,43,291,168)
    label(s,'Level',f'Modal/Window/Content/UpgradePage/{name}','Lv.2',10,213,311,27,16,None,True)
label(s,'Arrow','Modal/Window/Content/UpgradePage','➜',346,154,49,60,35,'0.64,0.43,0.16,1',True)
label(s,'CostHeading','Modal/Window/Content/UpgradePage','所需金币',8,329,730,28,17)
control(s,'GoldCost','Panel','Modal/Window/Content/UpgradePage',8,369,368,65,INSET)
label(s,'Value','Modal/Window/Content/UpgradePage/GoldCost','◆  350',8,0,352,65,20,None,True)
label(s,'Status','Modal/Window/Content/UpgradePage','',8,444,730,26,15,'0.44,0.38,0.28,1')
button(s,'Confirm','Modal/Window/Content/UpgradePage','确认升级',8,483,478,51)
button(s,'Cancel','Modal/Window/Content/UpgradePage','暂时离开',502,483,234,51)

# guild candidates: four rows, each opening the detail page
control(s,'RecruitPage','Control','Modal/Window/Content',0,0,752,535,'visible = false\n')
label(s,'Heading','Modal/Window/Content/RecruitPage','今日到访的冒险者',8,4,730,42,26)
label(s,'Capacity','Modal/Window/Content/RecruitPage','今日到访 0 人',8,49,730,30,17,'0.48,0.4,0.3,1')
for i in range(4):
    path=f'Modal/Window/Content/RecruitPage/Recruit{i}'
    control(s,f'Recruit{i}','Panel','Modal/Window/Content/RecruitPage',8,104+i*98,728,94,INSET)
    tex(s,'Portrait',path,'p0',8,3,88,88)
    label(s,'Name',path,'冒险者',104,6,220,34,22)
    label(s,'Role',path,'游侠 Lv.2',104,40,220,26,14,'0.5,0.41,0.28,1')
    label(s,'Info',path,'天赋：寻踪     战力 40',330,24,200,46,16)
    button(s,'Detail',path,'详情',520,22,78,50,'theme_override_font_sizes/font_size = 15\n')
    button(s,'Hire',path,'◆ 100 招募',604,22,116,50,'theme_override_font_sizes/font_size = 14\n')
label(s,'Note','Modal/Window/Content/RecruitPage','点击「详情」查看冒险者的装备与能力。',8,500,730,26,14,'0.48,0.4,0.3,1',False,True)

# merchant: stock on the left, own bag on the right
control(s,'MarketPage','Control','Modal/Window/Content',0,0,752,535,'visible = false\n')
label(s,'Heading','Modal/Window/Content/MarketPage','商人 · 第 1 周的货物',8,4,730,42,26)
label(s,'StockCaption','Modal/Window/Content/MarketPage','本周货物',8,52,340,26,16,'0.48,0.4,0.3,1')
label(s,'BagCaption','Modal/Window/Content/MarketPage','你的行囊',388,52,340,26,16,'0.48,0.4,0.3,1')
for i in range(5):
    path=f'Modal/Window/Content/MarketPage/Stock{i}'
    control(s,f'Stock{i}','Panel','Modal/Window/Content/MarketPage',8,84+i*80,360,76,INSET)
    control(s,'Glyph','Panel',path,8,6,64,64)
    label(s,'Text',path+'/Glyph','武',0,0,64,64,30,'0.98,0.91,0.72,1',True)
    label(s,'Name',path,'铁剑',80,6,180,28,18)
    label(s,'Attr',path,'攻 +6',80,34,240,24,13,'0.48,0.4,0.3,1')
    button(s,'Buy',path,'◆ 220',268,14,84,48,'theme_override_font_sizes/font_size = 14\n')
for i in range(5):
    path=f'Modal/Window/Content/MarketPage/Bag{i}'
    control(s,f'Bag{i}','Panel','Modal/Window/Content/MarketPage',388,84+i*80,360,76,INSET)
    control(s,'Glyph','Panel',path,8,6,64,64)
    label(s,'Text',path+'/Glyph','甲',0,0,64,64,30,'0.98,0.91,0.72,1',True)
    label(s,'Name',path,'皮甲',80,6,180,28,18)
    label(s,'Attr',path,'防 +4',80,34,240,24,13,'0.48,0.4,0.3,1')
    button(s,'Sell',path,'◆ 126',268,14,84,48,'theme_override_font_sizes/font_size = 14\n')
label(s,'BagNote','Modal/Window/Content/MarketPage','行囊空空如也。',8,492,730,26,14,'0.48,0.4,0.3,1',False,True)

# gate: what the wall does for the night
control(s,'GatePage','Control','Modal/Window/Content',0,0,752,535,'visible = false\n')
label(s,'Heading','Modal/Window/Content/GatePage','城墙防线',8,4,730,42,26)
label(s,'LevelCaption','Modal/Window/Content/GatePage','城墙等级',8,70,300,24,15,'0.48,0.4,0.3,1')
label(s,'LevelValue','Modal/Window/Content/GatePage','Lv.2',8,94,320,44,30)
label(s,'DeployCaption','Modal/Window/Content/GatePage','每晚上阵人数',8,156,300,24,15,'0.48,0.4,0.3,1')
label(s,'DeployValue','Modal/Window/Content/GatePage','8 人',8,180,320,44,30)
label(s,'DurabilityCaption','Modal/Window/Content/GatePage','城墙耐久',8,242,300,24,15,'0.48,0.4,0.3,1')
label(s,'DurabilityValue','Modal/Window/Content/GatePage','1,200',8,266,320,44,30)
label(s,'Note','Modal/Window/Content/GatePage','城墙决定每晚上阵的冒险者人数（0-4 级：4 / 6 / 8 / 10 / 12）。',380,94,360,150,16,'0.44,0.38,0.28,1',False,True)
button(s,'OpenNight','Modal/Window/Content/GatePage','前往夜晚守城',380,270,300,56,'theme_override_font_sizes/font_size = 18\n')

control(s,'ReportPage','Control','Modal/Window/Content',0,0,752,535,'visible = false\n')
label(s,'Heading','Modal/Window/Content/ReportPage','领地纪事',8,4,730,49,26)
label(s,'Text','Modal/Window/Content/ReportPage','',8,70,732,380,18,None,False,True)
button(s,'Back','Modal/Window/Content/ReportPage','返回城镇',8,479,728,55)

# ---------------------------------------------------------------- adventurer detail
control(s,'PersonWindow','Panel','Modal',250,150,1100,750,'visible = false\ntheme_override_styles/panel = SubResource("paper")\n')
label(s,'Title','Modal/PersonWindow','艾琳',30,14,700,44,30)
button(s,'Close','Modal/PersonWindow','×',1018,24,53,51,'theme_override_font_sizes/font_size = 28\n')
control(s,'PortraitFrame','Panel','Modal/PersonWindow',28,86,300,470,INSET)
tex(s,'Portrait','Modal/PersonWindow','p0',38,96,280,440)
label(s,'Name','Modal/PersonWindow','艾琳',28,562,300,38,26,None,True)
label(s,'Meta','Modal/PersonWindow','人类 · 治愈师 · Lv.12',28,600,300,26,14,'0.48,0.4,0.3,1',True)
for i,name in enumerate(['人物详情','装备','能力']):
    button(s,['PersonTab','GearTab','SkillTab'][i],'Modal/PersonWindow',name,350+i*238,86,230,44,'toggle_mode = true\n')
control(s,'PersonPage','Control','Modal/PersonWindow',350,148,720,470)
label(s,'Heading','Modal/PersonWindow/PersonPage','人物详情',0,0,720,40,24)
label(s,'Stats','Modal/PersonWindow/PersonPage','',0,52,720,220,19)
label(s,'Bio','Modal/PersonWindow/PersonPage','',0,286,720,140,16,'0.44,0.38,0.28,1',False,True)

control(s,'GearPage','Control','Modal/PersonWindow',350,148,720,470,'visible = false\n')
for i,slot in enumerate(['weapon','armor','trinket1','trinket2']):
    y=i*106
    path=f'Modal/PersonWindow/GearPage/{slot.capitalize()}'
    control(s,slot.capitalize(),'Panel','Modal/PersonWindow/GearPage',0,y,720,100,INSET)
    control(s,'Glyph','Panel',path,10,10,80,80)
    label(s,'Text',path+'/Glyph','武',0,0,80,80,34,'0.98,0.91,0.72,1',True)
    label(s,'SlotName',path,'武器',104,8,200,24,14,'0.48,0.4,0.3,1')
    label(s,'ItemName',path,'— 空 —',104,30,430,30,20)
    label(s,'Attr',path,'点击 ▶ 装备',104,60,430,26,13,'0.48,0.4,0.3,1')
    button(s,'Prev',path,'◀',556,24,54,52,'theme_override_font_sizes/font_size = 16\n')
    button(s,'Next',path,'▶',622,24,54,52,'theme_override_font_sizes/font_size = 16\n')
label(s,'Note','Modal/PersonWindow/GearPage','行囊 0 件',0,436,720,24,14,'0.48,0.4,0.3,1',False,True)

control(s,'SkillPage','Control','Modal/PersonWindow',350,148,720,470,'visible = false\n')
label(s,'Heading','Modal/PersonWindow/SkillPage','能力',0,0,720,40,24)
label(s,'Text','Modal/PersonWindow/SkillPage','',0,52,720,380,18,None,False,True)
button(s,'Action','Modal/PersonWindow','招募 · ◆ 100',350,626,320,52,'theme_override_font_sizes/font_size = 19\n')

# ---------------------------------------------------------------- roster grid
control(s,'RosterWindow','Panel','Modal',210,168,1180,730,'visible = false\ntheme_override_styles/panel = SubResource("paper")\n')
label(s,'Title','Modal/RosterWindow','冒险者名册',30,16,700,42,30)
label(s,'Capacity','Modal/RosterWindow','编制 0 / 4',30,58,900,26,15,'0.48,0.4,0.3,1')
button(s,'Close','Modal/RosterWindow','×',1098,24,53,51,'theme_override_font_sizes/font_size = 28\n')
for i in range(16):
    col=i%4;row=int(i/4)
    path=f'Modal/RosterWindow/Card{i}'
    control(s,f'Card{i}','Panel','Modal/RosterWindow',40+col*272,96+row*152,250,140,INSET)
    tex(s,'Portrait',path,'p0',8,8,88,88)
    label(s,'Name',path,'冒险者',104,12,140,30,18)
    label(s,'Level',path,'游侠 Lv.2',104,44,140,24,13,'0.48,0.4,0.3,1')
    label(s,'Power',path,'战力 40',104,70,140,24,13)
label(s,'Note','Modal/RosterWindow','点击卡片查看冒险者详情，装备与能力都在那里。',40,700,1080,24,14,'0.48,0.4,0.3,1')
label(s,'EmptyTip','Modal/RosterWindow','名册空无一人。先去冒险者工会，在今日到访者中招募第一位伙伴。',40,300,1080,80,21,'0.48,0.4,0.3,1',True)

s.save('scenes/ui/town_hud.tscn')

s=Scene();s.resource('Script','scripts/town.gd','script');s.resource('PackedScene','scenes/environment.tscn','environment');s.resource('PackedScene','scenes/ui/town_hud.tscn','ui')
for id in sizes:s.resource('PackedScene',f'scenes/buildings/{id}.tscn',id)
s.node('Town','Node2D',props='script = ExtResource("script")\n')
s.node('Environment',None,'.',instance='environment')
s.node('Buildings','Node2D','.', 'z_index = 3\ny_sort_enabled = true\n')
positions={'manor':(800,330),'library':(345,425),'embassy':(1255,322),'guild':(800,608),'tavern':(1260,548),'church':(330,736),'market':(1260,750),'gate':(800,836),'dungeon':(800,978)}
for id in positions:
    x,y=positions[id];level={'guild':2,'manor':2,'library':1,'market':1,'embassy':0,'tavern':0,'church':0,'gate':2,'dungeon':1}[id]
    s.node(id.capitalize(),None,'Buildings',f'position = Vector2({x},{y})\nlevel = {level}\n',instance=id)
s.node('Interface','CanvasLayer','.')
s.node('HUD',None,'Interface',instance='ui')
s.node('ToastTimer','Timer','.', 'wait_time = 3.5\none_shot = true\n')
s.save('scenes/town.tscn')
presets=[
 {'guild':1,'manor':1,'library':0,'embassy':0,'tavern':0,'church':0,'market':0,'gate':1,'dungeon':1},
 {'guild':2,'manor':2,'library':1,'embassy':0,'tavern':0,'church':0,'market':1,'gate':2,'dungeon':1},
 {'guild':3,'manor':3,'library':3,'embassy':1,'tavern':2,'church':1,'market':3,'gate':3,'dungeon':1},
 {key:(1 if key=='dungeon' else 4) for key in positions},
]
for i,preset in enumerate(presets,1):
    text='[gd_scene load_steps=2 format=3]\n\n[ext_resource type="PackedScene" path="res://scenes/town.tscn" id="town"]\n\n'
    text+=f'[node name="TownStage{i}" instance=ExtResource("town")]\nstage_on_start = {i}\n\n'
    for id,level in preset.items():text+=f'[node name="{id.capitalize()}" parent="Buildings" index="{list(positions).index(id)}"]\nlevel = {level}\n\n'
    for b in range(1,5):text+=f'[node name="BoundaryLevel{b}" parent="Environment" index="{3+b}"]\nvisible = {str(i==b).lower()}\n\n'
    for name,index in [('StoneRoads',2),('TownGardens',9),('TownDecorations',10)]:text+=f'[node name="{name}" parent="Environment" index="{index}"]\nvisible = {str(i>=2).lower()}\n\n'
    text+='[editable path="Environment"]\n'
    write(f'scenes/stages/stage_{i:02d}.tscn',text)
print('Saved nine building scenes, the complete HUD scene and the town scene.')

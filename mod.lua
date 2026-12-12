--[[
	◆ Nebula Shader · 星云光影  v2.1
	Roblox 客户端光影 / 滤镜增强脚本 —— 只改变你自己屏幕上的画面，不影响其他玩家

	▸ 执行器:  loadstring(game:HttpGet("你的RAW链接"))()
	▸ Studio:  新建 LocalScript 放入 StarterPlayer > StarterPlayerScripts，粘贴全部代码

	▸ 默认 RightShift 显示 / 隐藏面板；手机端点击屏幕左侧 ◆ 悬浮按钮
	▸ 14 种风格滤镜 · 6 项实时调节 · 平滑过渡 · 关闭 / 卸载自动还原原始画面

	▸ 可在 loadstring 之前用全局配置覆盖下方默认设置:
	      getgenv().NebulaShaderConfig = { DefaultPreset = "cinematic", ToggleKey = "RightControl" }
	▸ 其他脚本可调用:
	      getgenv().NebulaShader.SetPreset("horror")
	      getgenv().NebulaShader.Disable()

	滤镜 ID:
	  realistic 真实增强  | cinematic 电影大片   | golden 黄金黄昏  | cyberpunk 赛博霓虹
	  horror 恐怖阴森     | anime 清新动漫       | vintage 复古胶片 | winter 冰雪寒冬
	  moonlight 月夜静谧  | competitive 竞技清晰 | noir 黑白默片    | dreamy 梦幻仙境
	  wasteland 末日废土  | lite 流畅轻量
]]

--==[ CONFIG START ]==--
local DEFAULT_CONFIG = {
	DefaultPreset       = "realistic",              -- 启动滤镜 ID（"none" = 启动时不开启）
	ToggleKey           = Enum.KeyCode.RightShift,  -- 显示 / 隐藏面板的按键
	ShowGUI             = true,                     -- 启动时显示控制面板
	Intensity           = 1,                        -- 滤镜强度 0 ~ 1
	TransitionTime      = 1.2,                      -- 切换过渡时长（秒），0 = 瞬间切换
	RealisticLighting   = true,                     -- 尝试开启高质量光照（LightingStyle / Future）
	OverrideGameEffects = true,                     -- 暂停游戏自带 Bloom / SunRays / 景深，防止叠加过曝
	LockLighting        = false,                    -- 锁定光影：游戏改动光照时自动改回
	KeepGameTime        = false,                    -- 保持游戏原时间（忽略滤镜自带的昼夜时间）
	DepthOfField        = true,                     -- 景深模糊
	SunRays             = true,                     -- 阳光射线
	Shadows             = true,                     -- 全局阴影
	Vignette            = true,                     -- 暗角
	Letterbox           = false,                    -- 电影黑边
	Notifications       = true,                     -- 加载完成通知
}
--==[ CONFIG END ]==--

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Players          = game:GetService("Players")
local Lighting         = game:GetService("Lighting")
local TweenService     = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local StarterGui       = game:GetService("StarterGui")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
	task.wait()
	LocalPlayer = Players.LocalPlayer
end

local VERSION = "2.1"
local ENV = (type(getgenv) == "function" and getgenv()) or _G

-- 重复执行时，先干净地卸载旧实例
if type(ENV.__NebulaShader) == "table" and type(ENV.__NebulaShader.Destroy) == "function" then
	pcall(ENV.__NebulaShader.Destroy)
end

------------------------------------------------------------------
-- 配置合并
------------------------------------------------------------------
local Config = {}
for k, v in pairs(DEFAULT_CONFIG) do
	Config[k] = v
end
if type(ENV.NebulaShaderConfig) == "table" then
	for k, v in pairs(ENV.NebulaShaderConfig) do
		Config[k] = v
	end
end
if type(Config.ToggleKey) == "string" then
	local ok, key = pcall(function()
		return Enum.KeyCode[Config.ToggleKey]
	end)
	Config.ToggleKey = ok and key or nil
end
if typeof(Config.ToggleKey) ~= "EnumItem" then
	Config.ToggleKey = Enum.KeyCode.RightShift
end
Config.Intensity = math.clamp(tonumber(Config.Intensity) or 1, 0, 1)
Config.TransitionTime = math.max(tonumber(Config.TransitionTime) or 1.2, 0)

------------------------------------------------------------------
-- 工具函数
------------------------------------------------------------------
local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local function lerpValue(a, b, t)
	if type(a) == "number" and type(b) == "number" then
		return a + (b - a) * t
	end
	if typeof(a) == "Color3" and typeof(b) == "Color3" then
		return a:Lerp(b, t)
	end
	if t >= 0.5 then
		return b
	end
	return a
end

local function approxEqual(a, b)
	local ta = typeof(a)
	if ta ~= typeof(b) then
		return false
	end
	if ta == "number" then
		return math.abs(a - b) < 1e-3
	end
	if ta == "Color3" then
		return math.abs(a.R - b.R) < 0.004 and math.abs(a.G - b.G) < 0.004 and math.abs(a.B - b.B) < 0.004
	end
	return a == b
end

local function mulColor(a, b)
	return Color3.new(a.R * b.R, a.G * b.G, a.B * b.B)
end

-- 普通赋值失败时，尝试执行器的 sethiddenproperty
local function trySet(inst, prop, value)
	local ok = pcall(function()
		inst[prop] = value
	end)
	if not ok and type(sethiddenproperty) == "function" then
		ok = pcall(sethiddenproperty, inst, prop, value)
	end
	return ok
end

local function tryGet(inst, prop)
	local ok, value = pcall(function()
		return inst[prop]
	end)
	if ok then
		return value
	end
	if type(gethiddenproperty) == "function" then
		local ok2, value2 = pcall(gethiddenproperty, inst, prop)
		if ok2 then
			return value2
		end
	end
	return nil
end

------------------------------------------------------------------
-- 滤镜预设
--   Lighting        : Lighting 服务属性
--   ClockTime       : 滤镜自带时间（nil = 不改变游戏时间）
--   Style           : LightingStyle（Realistic / Soft）
--   Bloom / ColorCorrection / SunRays / DepthOfField / Atmosphere : 后期特效
--   Vignette        : 暗角强度 0 ~ 1
------------------------------------------------------------------
local Presets = {
	realistic = {
		Name = "真实增强", Desc = "均衡提升画质 · 通用", Accent = rgb(90, 170, 255), Style = "Realistic", Vignette = 0.18,
		Lighting = {
			Brightness = 2.5, ExposureCompensation = 0.1, ShadowSoftness = 0.18,
			Ambient = rgb(62, 64, 72), OutdoorAmbient = rgb(122, 124, 134),
			ColorShift_Top = rgb(118, 110, 96), ColorShift_Bottom = BLACK,
			EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1,
		},
		Bloom = { Intensity = 0.35, Size = 28, Threshold = 1.25 },
		ColorCorrection = { Brightness = 0.02, Contrast = 0.14, Saturation = 0.12, TintColor = rgb(255, 251, 245) },
		SunRays = { Intensity = 0.07, Spread = 0.75 },
		DepthOfField = { FarIntensity = 0.08, NearIntensity = 0, FocusDistance = 90, InFocusRadius = 50 },
		Atmosphere = { Density = 0.3, Offset = 0.25, Color = rgb(199, 210, 225), Decay = rgb(106, 116, 132), Glare = 0.2, Haze = 1.3 },
	},
	cinematic = {
		Name = "电影大片", Desc = "青橙色调 · 剧情冒险", Accent = rgb(255, 150, 70), Style = "Realistic", Vignette = 0.38,
		Lighting = {
			Brightness = 2.2, ExposureCompensation = 0, ShadowSoftness = 0.12,
			Ambient = rgb(42, 50, 60), OutdoorAmbient = rgb(92, 104, 120),
			ColorShift_Top = rgb(150, 110, 70), ColorShift_Bottom = rgb(20, 45, 60),
			EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1,
		},
		Bloom = { Intensity = 0.55, Size = 36, Threshold = 1.05 },
		ColorCorrection = { Brightness = -0.02, Contrast = 0.26, Saturation = -0.04, TintColor = rgb(255, 238, 222) },
		SunRays = { Intensity = 0.12, Spread = 0.6 },
		DepthOfField = { FarIntensity = 0.22, NearIntensity = 0.25, FocusDistance = 45, InFocusRadius = 32 },
		Atmosphere = { Density = 0.36, Offset = 0.12, Color = rgb(172, 192, 212), Decay = rgb(92, 112, 134), Glare = 0.35, Haze = 1.7 },
	},
	golden = {
		Name = "黄金黄昏", Desc = "暖阳夕照 · 开放世界", Accent = rgb(255, 190, 80), Style = "Realistic", Vignette = 0.25, ClockTime = 17.6,
		Lighting = {
			Brightness = 2.4, ExposureCompensation = 0.12, ShadowSoftness = 0.22, GeographicLatitude = 38,
			Ambient = rgb(92, 64, 52), OutdoorAmbient = rgb(150, 108, 84),
			ColorShift_Top = rgb(200, 120, 50), ColorShift_Bottom = rgb(92, 54, 40),
			EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1,
		},
		Bloom = { Intensity = 0.7, Size = 40, Threshold = 0.95 },
		ColorCorrection = { Brightness = 0.03, Contrast = 0.16, Saturation = 0.22, TintColor = rgb(255, 226, 192) },
		SunRays = { Intensity = 0.22, Spread = 0.85 },
		DepthOfField = { FarIntensity = 0.12, NearIntensity = 0, FocusDistance = 70, InFocusRadius = 50 },
		Atmosphere = { Density = 0.38, Offset = 0.2, Color = rgb(255, 192, 142), Decay = rgb(204, 112, 82), Glare = 0.9, Haze = 2.2 },
	},
	cyberpunk = {
		Name = "赛博霓虹", Desc = "紫青夜色 · 城市科幻", Accent = rgb(255, 70, 200), Style = "Realistic", Vignette = 0.35, ClockTime = 21.5,
		Lighting = {
			Brightness = 1.6, ExposureCompensation = 0.35, ShadowSoftness = 0.3,
			Ambient = rgb(70, 40, 100), OutdoorAmbient = rgb(84, 52, 132),
			ColorShift_Top = rgb(200, 40, 160), ColorShift_Bottom = rgb(0, 120, 200),
			EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1,
		},
		Bloom = { Intensity = 1, Size = 48, Threshold = 0.8 },
		ColorCorrection = { Brightness = 0.03, Contrast = 0.3, Saturation = 0.42, TintColor = rgb(236, 216, 255) },
		SunRays = { Intensity = 0.04, Spread = 0.3 },
		DepthOfField = { FarIntensity = 0.14, NearIntensity = 0, FocusDistance = 55, InFocusRadius = 40 },
		Atmosphere = { Density = 0.4, Offset = 0.05, Color = rgb(124, 64, 204), Decay = rgb(40, 176, 255), Glare = 0.25, Haze = 2 },
	},
	horror = {
		Name = "恐怖阴森", Desc = "压抑雾气 · 恐怖解谜", Accent = rgb(225, 60, 70), Style = "Realistic", Vignette = 0.6,
		Lighting = {
			Brightness = 1.1, ExposureCompensation = -0.35, ShadowSoftness = 0.35,
			Ambient = rgb(26, 32, 32), OutdoorAmbient = rgb(48, 58, 58),
			ColorShift_Top = rgb(60, 80, 70), ColorShift_Bottom = rgb(10, 20, 16),
			EnvironmentDiffuseScale = 0.6, EnvironmentSpecularScale = 0.8,
		},
		Bloom = { Intensity = 0.2, Size = 22, Threshold = 1.6 },
		ColorCorrection = { Brightness = -0.04, Contrast = 0.34, Saturation = -0.5, TintColor = rgb(208, 226, 216) },
		SunRays = { Intensity = 0, Spread = 0.5 },
		DepthOfField = { FarIntensity = 0.3, NearIntensity = 0, FocusDistance = 28, InFocusRadius = 22 },
		Atmosphere = { Density = 0.55, Offset = 0, Color = rgb(92, 106, 102), Decay = rgb(40, 50, 46), Glare = 0, Haze = 3 },
	},
	anime = {
		Name = "清新动漫", Desc = "明亮柔和 · 动漫格斗", Accent = rgb(255, 140, 200), Style = "Soft", Vignette = 0,
		Lighting = {
			Brightness = 3, ExposureCompensation = 0.22, ShadowSoftness = 0.6,
			Ambient = rgb(138, 138, 160), OutdoorAmbient = rgb(172, 172, 194),
			ColorShift_Top = rgb(130, 120, 125), ColorShift_Bottom = rgb(90, 110, 150),
			EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 0.5,
		},
		Bloom = { Intensity = 0.55, Size = 40, Threshold = 1 },
		ColorCorrection = { Brightness = 0.04, Contrast = -0.04, Saturation = 0.34, TintColor = rgb(255, 246, 250) },
		SunRays = { Intensity = 0.12, Spread = 1 },
		DepthOfField = { FarIntensity = 0, NearIntensity = 0, FocusDistance = 100, InFocusRadius = 50 },
		Atmosphere = { Density = 0.24, Offset = 0.3, Color = rgb(212, 226, 255), Decay = rgb(172, 200, 255), Glare = 0.3, Haze = 0.8 },
	},
	vintage = {
		Name = "复古胶片", Desc = "褪色暖调 · 怀旧经典", Accent = rgb(214, 172, 120), Style = "Realistic", Vignette = 0.45,
		Lighting = {
			Brightness = 2, ExposureCompensation = 0.05, ShadowSoftness = 0.3,
			Ambient = rgb(100, 86, 72), OutdoorAmbient = rgb(140, 122, 98),
			ColorShift_Top = rgb(160, 130, 90), ColorShift_Bottom = rgb(60, 45, 30),
			EnvironmentDiffuseScale = 0.8, EnvironmentSpecularScale = 0.6,
		},
		Bloom = { Intensity = 0.5, Size = 32, Threshold = 1.15 },
		ColorCorrection = { Brightness = 0.04, Contrast = -0.06, Saturation = -0.34, TintColor = rgb(255, 230, 196) },
		SunRays = { Intensity = 0.1, Spread = 0.7 },
		DepthOfField = { FarIntensity = 0.15, NearIntensity = 0, FocusDistance = 60, InFocusRadius = 40 },
		Atmosphere = { Density = 0.32, Offset = 0.15, Color = rgb(222, 196, 162), Decay = rgb(150, 122, 92), Glare = 0.2, Haze = 1.8 },
	},
	winter = {
		Name = "冰雪寒冬", Desc = "冷冽通透 · 雪地地图", Accent = rgb(140, 210, 255), Style = "Realistic", Vignette = 0.2,
		Lighting = {
			Brightness = 2.8, ExposureCompensation = 0.12, ShadowSoftness = 0.25,
			Ambient = rgb(110, 126, 152), OutdoorAmbient = rgb(150, 170, 202),
			ColorShift_Top = rgb(110, 135, 170), ColorShift_Bottom = rgb(70, 95, 140),
			EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1,
		},
		Bloom = { Intensity = 0.55, Size = 36, Threshold = 1.05 },
		ColorCorrection = { Brightness = 0.03, Contrast = 0.12, Saturation = -0.1, TintColor = rgb(226, 240, 255) },
		SunRays = { Intensity = 0.1, Spread = 0.8 },
		DepthOfField = { FarIntensity = 0.1, NearIntensity = 0, FocusDistance = 80, InFocusRadius = 50 },
		Atmosphere = { Density = 0.42, Offset = 0.2, Color = rgb(202, 222, 246), Decay = rgb(150, 182, 232), Glare = 0.4, Haze = 2 },
	},
	moonlight = {
		Name = "月夜静谧", Desc = "蓝调月光 · 夜间探索", Accent = rgb(130, 140, 255), Style = "Realistic", Vignette = 0.35, ClockTime = 23.5,
		Lighting = {
			Brightness = 2, ExposureCompensation = 0.45, ShadowSoftness = 0.3,
			Ambient = rgb(42, 52, 84), OutdoorAmbient = rgb(64, 78, 124),
			ColorShift_Top = rgb(80, 100, 170), ColorShift_Bottom = rgb(15, 22, 45),
			EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1,
		},
		Bloom = { Intensity = 0.7, Size = 40, Threshold = 0.9 },
		ColorCorrection = { Brightness = 0.02, Contrast = 0.15, Saturation = -0.15, TintColor = rgb(206, 216, 255) },
		SunRays = { Intensity = 0.06, Spread = 0.5 },
		DepthOfField = { FarIntensity = 0.14, NearIntensity = 0, FocusDistance = 60, InFocusRadius = 45 },
		Atmosphere = { Density = 0.38, Offset = 0.05, Color = rgb(82, 102, 162), Decay = rgb(30, 42, 92), Glare = 0.1, Haze = 1.5 },
	},
	competitive = {
		Name = "竞技清晰", Desc = "高清无雾 · FPS / PVP", Accent = rgb(80, 230, 160), Style = "Realistic", Vignette = 0,
		Lighting = {
			Brightness = 2.8, ExposureCompensation = 0.18, ShadowSoftness = 0.1,
			Ambient = rgb(120, 120, 124), OutdoorAmbient = rgb(150, 150, 154),
			ColorShift_Top = BLACK, ColorShift_Bottom = BLACK,
			EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 0.5,
		},
		Bloom = { Intensity = 0.1, Size = 16, Threshold = 2 },
		ColorCorrection = { Brightness = 0.03, Contrast = 0.1, Saturation = 0.18, TintColor = WHITE },
		SunRays = { Intensity = 0, Spread = 0.5 },
		DepthOfField = { FarIntensity = 0, NearIntensity = 0, FocusDistance = 100, InFocusRadius = 50 },
		Atmosphere = { Density = 0.12, Offset = 0, Color = rgb(199, 205, 215), Decay = rgb(106, 112, 125), Glare = 0, Haze = 0 },
	},
	noir = {
		Name = "黑白默片", Desc = "高反差黑白 · 艺术截图", Accent = rgb(205, 205, 210), Style = "Realistic", Vignette = 0.55,
		Lighting = {
			Brightness = 2.3, ExposureCompensation = 0, ShadowSoftness = 0.1,
			Ambient = rgb(50, 50, 50), OutdoorAmbient = rgb(92, 92, 92),
			ColorShift_Top = rgb(90, 90, 90), ColorShift_Bottom = BLACK,
			EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1,
		},
		Bloom = { Intensity = 0.45, Size = 30, Threshold = 1.1 },
		ColorCorrection = { Brightness = 0, Contrast = 0.42, Saturation = -1, TintColor = WHITE },
		SunRays = { Intensity = 0.1, Spread = 0.6 },
		DepthOfField = { FarIntensity = 0.2, NearIntensity = 0, FocusDistance = 50, InFocusRadius = 35 },
		Atmosphere = { Density = 0.35, Offset = 0.1, Color = rgb(180, 180, 180), Decay = rgb(90, 90, 90), Glare = 0, Haze = 1.5 },
	},
	dreamy = {
		Name = "梦幻仙境", Desc = "粉紫柔光 · 跑酷幻想", Accent = rgb(200, 140, 255), Style = "Soft", Vignette = 0.15,
		Lighting = {
			Brightness = 2.6, ExposureCompensation = 0.2, ShadowSoftness = 0.7,
			Ambient = rgb(130, 100, 150), OutdoorAmbient = rgb(170, 140, 192),
			ColorShift_Top = rgb(170, 120, 170), ColorShift_Bottom = rgb(100, 80, 180),
			EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 0.8,
		},
		Bloom = { Intensity = 0.9, Size = 56, Threshold = 0.85 },
		ColorCorrection = { Brightness = 0.04, Contrast = 0, Saturation = 0.25, TintColor = rgb(255, 236, 250) },
		SunRays = { Intensity = 0.2, Spread = 1 },
		DepthOfField = { FarIntensity = 0.2, NearIntensity = 0, FocusDistance = 60, InFocusRadius = 40 },
		Atmosphere = { Density = 0.35, Offset = 0.25, Color = rgb(240, 202, 255), Decay = rgb(182, 142, 255), Glare = 0.6, Haze = 1.8 },
	},
	wasteland = {
		Name = "末日废土", Desc = "沙尘昏黄 · 生存战争", Accent = rgb(232, 140, 60), Style = "Realistic", Vignette = 0.4,
		Lighting = {
			Brightness = 2.3, ExposureCompensation = 0, ShadowSoftness = 0.2,
			Ambient = rgb(92, 72, 52), OutdoorAmbient = rgb(132, 102, 72),
			ColorShift_Top = rgb(170, 110, 60), ColorShift_Bottom = rgb(60, 40, 20),
			EnvironmentDiffuseScale = 0.8, EnvironmentSpecularScale = 0.6,
		},
		Bloom = { Intensity = 0.45, Size = 30, Threshold = 1.15 },
		ColorCorrection = { Brightness = 0, Contrast = 0.2, Saturation = -0.28, TintColor = rgb(255, 226, 186) },
		SunRays = { Intensity = 0.15, Spread = 0.8 },
		DepthOfField = { FarIntensity = 0.2, NearIntensity = 0, FocusDistance = 55, InFocusRadius = 40 },
		Atmosphere = { Density = 0.5, Offset = 0.1, Color = rgb(202, 152, 102), Decay = rgb(142, 92, 52), Glare = 0.4, Haze = 2.6 },
	},
	lite = {
		Name = "流畅轻量", Desc = "低配手机 · 稳帧优先", Accent = rgb(160, 220, 90), Style = "Soft", Performance = true, NoShadows = true, Vignette = 0,
		Lighting = {
			Brightness = 2.4, ExposureCompensation = 0.1, ShadowSoftness = 0.5,
			Ambient = rgb(110, 110, 118), OutdoorAmbient = rgb(140, 140, 148),
			ColorShift_Top = BLACK, ColorShift_Bottom = BLACK,
			EnvironmentDiffuseScale = 0.5, EnvironmentSpecularScale = 0.3,
		},
		Bloom = { Intensity = 0, Size = 24, Threshold = 2 },
		ColorCorrection = { Brightness = 0.02, Contrast = 0.08, Saturation = 0.1, TintColor = WHITE },
		SunRays = { Intensity = 0, Spread = 0.5 },
		DepthOfField = { FarIntensity = 0, NearIntensity = 0, FocusDistance = 100, InFocusRadius = 50 },
		Atmosphere = { Density = 0.2, Offset = 0.1, Color = rgb(199, 210, 225), Decay = rgb(106, 116, 132), Glare = 0, Haze = 0.5 },
	},
}

local PresetOrder = {
	"realistic", "cinematic", "golden", "cyberpunk", "horror", "anime", "vintage",
	"winter", "moonlight", "competitive", "noir", "dreamy", "wasteland", "lite",
}

-- 特效的“中性值”（强度为 0 时等同于没有这个特效）
local NEUTRAL = {
	Bloom           = { Intensity = 0, Size = 24, Threshold = 2 },
	ColorCorrection = { Brightness = 0, Contrast = 0, Saturation = 0, TintColor = WHITE },
	SunRays         = { Intensity = 0, Spread = 1 },
	DepthOfField    = { FarIntensity = 0, NearIntensity = 0, FocusDistance = 100, InFocusRadius = 50 },
}

local EFFECT_CLASS = {
	Bloom = "BloomEffect",
	ColorCorrection = "ColorCorrectionEffect",
	SunRays = "SunRaysEffect",
	DepthOfField = "DepthOfFieldEffect",
}

local OVERRIDE_CLASS = { BloomEffect = true, SunRaysEffect = true, DepthOfFieldEffect = true }
local ATMOS_PROPS = { "Density", "Offset", "Color", "Decay", "Glare", "Haze" }
local LIGHT_PROPS = {
	"Ambient", "OutdoorAmbient", "Brightness", "ExposureCompensation", "ShadowSoftness",
	"ColorShift_Top", "ColorShift_Bottom", "EnvironmentDiffuseScale", "EnvironmentSpecularScale",
	"GlobalShadows", "ClockTime", "GeographicLatitude", "FogColor",
}

------------------------------------------------------------------
-- 运行状态
------------------------------------------------------------------
local State = {
	Enabled = false,
	Preset = Presets[Config.DefaultPreset] and Config.DefaultPreset or "realistic",
	Intensity = Config.Intensity,
	Exposure = 0,
	Contrast = 0,
	Saturation = 0,
	Temperature = 0,
	BloomMul = 1,
	DepthOfField = Config.DepthOfField ~= false,
	SunRays = Config.SunRays ~= false,
	Shadows = Config.Shadows ~= false,
	Vignette = Config.Vignette ~= false,
	Letterbox = Config.Letterbox == true,
	Lock = Config.LockLighting == true,
	KeepTime = Config.KeepGameTime == true,
}

local Original = {}       -- 开启前的 Lighting 原始值
local Modified = {}       -- 被本脚本改动过的 Lighting 属性
local HiddenOriginal = {} -- LightingStyle 等隐藏属性的原始值
local Effects = {}        -- 本脚本创建的后期特效
local EffectToken = {}
local Overridden = {}     -- 被暂停的游戏自带特效 -> 原 Enabled
local Atmos = { Mode = "none" }
local ActiveTweens = {}
local Connections = {}
local LastTargets = nil
local LastStyleKey = nil
local CleanupToken = nil
local TransitionUntil = 0
local Alive = true

local function bind(connection)
	table.insert(Connections, connection)
	return connection
end

local function playTween(inst, info, props)
	local ok, tween = pcall(function()
		return TweenService:Create(inst, info, props)
	end)
	if not ok or not tween then
		return false
	end
	ActiveTweens[tween] = true
	tween.Completed:Connect(function()
		ActiveTweens[tween] = nil
	end)
	tween:Play()
	return true
end

-- 数值 / 颜色用 Tween 平滑过渡，其余类型直接赋值
local function tweenProps(inst, props, duration)
	if not inst then
		return
	end
	local tweenable, count = {}, 0
	for prop, value in pairs(props) do
		local kind = typeof(value)
		if duration > 0 and (kind == "number" or kind == "Color3") then
			tweenable[prop] = value
			count = count + 1
		else
			trySet(inst, prop, value)
		end
	end
	if count > 0 then
		local info = TweenInfo.new(duration, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
		if not playTween(inst, info, tweenable) then
			for prop, value in pairs(tweenable) do
				trySet(inst, prop, value)
			end
		end
	end
end

local function tweenClock(target, duration)
	local current = tryGet(Lighting, "ClockTime") or target
	if duration > 0 and math.abs(current - target) <= 12 then
		tweenProps(Lighting, { ClockTime = target }, duration)
	else
		trySet(Lighting, "ClockTime", target)
	end
end

------------------------------------------------------------------
-- 屏幕叠加层：暗角 + 电影黑边（放在 PlayerGui 底层，不遮挡游戏 UI）
------------------------------------------------------------------
local OverlayGui = Instance.new("ScreenGui")
OverlayGui.Name = "NebulaOverlay"
OverlayGui.IgnoreGuiInset = true
OverlayGui.ResetOnSpawn = false
OverlayGui.DisplayOrder = -1000
OverlayGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
pcall(function()
	OverlayGui.ScreenInsets = Enum.ScreenInsets.None
end)

local VignetteEdges = {}
local function makeEdge(size, position, rotation)
	local edge = Instance.new("Frame")
	edge.BorderSizePixel = 0
	edge.BackgroundColor3 = BLACK
	edge.BackgroundTransparency = 1
	edge.Size = size
	edge.Position = position
	pcall(function()
		edge.Interactable = false
	end)
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = rotation
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.45, 0.68),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Parent = edge
	edge.Parent = OverlayGui
	table.insert(VignetteEdges, edge)
end
makeEdge(UDim2.new(1, 0, 0.32, 0), UDim2.new(0, 0, 0, 0), 90)      -- 上
makeEdge(UDim2.new(1, 0, 0.32, 0), UDim2.new(0, 0, 0.68, 0), -90)  -- 下
makeEdge(UDim2.new(0.26, 0, 1, 0), UDim2.new(0, 0, 0, 0), 0)       -- 左
makeEdge(UDim2.new(0.26, 0, 1, 0), UDim2.new(0.74, 0, 0, 0), 180)  -- 右

local function makeBar(anchorY)
	local bar = Instance.new("Frame")
	bar.BorderSizePixel = 0
	bar.BackgroundColor3 = BLACK
	bar.AnchorPoint = Vector2.new(0, anchorY)
	bar.Position = UDim2.new(0, 0, anchorY, 0)
	bar.Size = UDim2.new(1, 0, 0, 0)
	pcall(function()
		bar.Interactable = false
	end)
	bar.Parent = OverlayGui
	return bar
end
local BarTop = makeBar(0)
local BarBottom = makeBar(1)

pcall(function()
	OverlayGui.Parent = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 10)
end)

local lastVignette, lastBar = -1, -1
local function updateOverlays(duration)
	local preset = State.Enabled and Presets[State.Preset]
	local vignette = 0
	if preset and State.Vignette then
		vignette = (preset.Vignette or 0) * State.Intensity
	end
	local bar = (State.Enabled and State.Letterbox) and 0.11 or 0
	if math.abs(vignette - lastVignette) < 1e-3 and math.abs(bar - lastBar) < 1e-3 then
		return
	end
	lastVignette, lastBar = vignette, bar
	local info = TweenInfo.new(math.max(duration, 0.25), Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
	for _, edge in ipairs(VignetteEdges) do
		TweenService:Create(edge, info, { BackgroundTransparency = 1 - vignette }):Play()
	end
	TweenService:Create(BarTop, info, { Size = UDim2.new(1, 0, bar, 0) }):Play()
	TweenService:Create(BarBottom, info, { Size = UDim2.new(1, 0, bar, 0) }):Play()
end

------------------------------------------------------------------
-- 原始画面快照 / 大气 / 游戏自带特效
------------------------------------------------------------------
local function snapshot()
	Original = {}
	for _, prop in ipairs(LIGHT_PROPS) do
		local value = tryGet(Lighting, prop)
		if value ~= nil then
			Original[prop] = value
		end
	end
end

local function setupAtmosphere()
	local existing = Lighting:FindFirstChildOfClass("Atmosphere")
	if existing then
		-- 游戏已有大气：直接调整它，卸载时还原
		local original = {}
		for _, prop in ipairs(ATMOS_PROPS) do
			original[prop] = existing[prop]
		end
		Atmos = { Mode = "atmos", Instance = existing, Created = false, Original = original }
	elseif (tonumber(Lighting.FogEnd) or 100000) < 5000 then
		-- 游戏使用经典雾效：创建 Atmosphere 会让雾失效，因此只给雾调色
		Atmos = { Mode = "fog" }
	else
		local atmosphere = Instance.new("Atmosphere")
		atmosphere.Name = "NebulaAtmosphere"
		atmosphere.Density, atmosphere.Offset, atmosphere.Glare, atmosphere.Haze = 0, 0, 0, 0
		atmosphere:SetAttribute("NebulaShader", true)
		atmosphere.Parent = Lighting
		Atmos = {
			Mode = "atmos", Instance = atmosphere, Created = true,
			Original = { Density = 0, Offset = 0, Color = rgb(199, 199, 199), Decay = rgb(106, 112, 125), Glare = 0, Haze = 0 },
		}
	end
end

local function isOurs(inst)
	return inst:GetAttribute("NebulaShader") == true
end

local function ensureEffects()
	local recreated = false
	for key, className in pairs(EFFECT_CLASS) do
		local inst = Effects[key]
		if not inst or inst.Parent ~= Lighting then
			local reparented = false
			if inst then
				reparented = pcall(function()
					inst.Parent = Lighting
				end)
			end
			if not reparented then
				local ok, fresh = pcall(Instance.new, className)
				if ok and fresh then
					fresh.Name = "Nebula" .. key
					fresh.Enabled = false
					for prop, value in pairs(NEUTRAL[key]) do
						trySet(fresh, prop, value)
					end
					fresh:SetAttribute("NebulaShader", true)
					Effects[key] = fresh
					fresh.Parent = Lighting
				end
			end
			recreated = true
		end
	end
	return recreated
end

local function overrideGameEffect(inst)
	if not (State.Enabled and Config.OverrideGameEffects) then
		return
	end
	if not OVERRIDE_CLASS[inst.ClassName] or isOurs(inst) then
		return
	end
	if Overridden[inst] == nil then
		Overridden[inst] = inst.Enabled
	end
	if inst.Enabled then
		pcall(function()
			inst.Enabled = false
		end)
	end
end

local function scanGameEffects()
	if not Config.OverrideGameEffects then
		return
	end
	for _, child in ipairs(Lighting:GetChildren()) do
		overrideGameEffect(child)
	end
	local camera = workspace.CurrentCamera
	if camera then
		for _, child in ipairs(camera:GetChildren()) do
			overrideGameEffect(child)
		end
	end
end

local function restoreGameEffects()
	for inst, wasEnabled in pairs(Overridden) do
		pcall(function()
			if inst.Parent then
				inst.Enabled = wasEnabled
			end
		end)
	end
	Overridden = {}
end

-- 特效强度为 0 时直接关闭，节省性能
local function setEffectActive(key, inst, active, duration)
	EffectToken[key] = (EffectToken[key] or 0) + 1
	if active then
		inst.Enabled = true
		return
	end
	if duration <= 0 then
		inst.Enabled = false
		return
	end
	local token = EffectToken[key]
	task.delay(duration + 0.05, function()
		if EffectToken[key] == token and inst.Parent then
			inst.Enabled = false
		end
	end)
end

------------------------------------------------------------------
-- 光照风格（LightingStyle / PrioritizeLightingQuality / Technology）
------------------------------------------------------------------
local function rememberHidden(prop)
	if HiddenOriginal[prop] == nil then
		HiddenOriginal[prop] = { value = tryGet(Lighting, prop) }
	end
end

local function applyLightingStyle(preset)
	if not Config.RealisticLighting then
		return
	end
	local styleName = preset.Style or "Realistic"
	local styled = false
	local okEnum, style = pcall(function()
		return Enum.LightingStyle[styleName]
	end)
	if okEnum and style then
		rememberHidden("LightingStyle")
		rememberHidden("PrioritizeLightingQuality")
		styled = trySet(Lighting, "LightingStyle", style)
		trySet(Lighting, "PrioritizeLightingQuality", not preset.Performance)
	end
	if not styled and type(sethiddenproperty) == "function" then
		-- 旧版客户端回退：Technology
		local techName = (styleName == "Soft") and "ShadowMap" or "Future"
		local okTech, tech = pcall(function()
			return Enum.Technology[techName]
		end)
		if okTech and tech then
			rememberHidden("Technology")
			pcall(sethiddenproperty, Lighting, "Technology", tech)
		end
	end
end

local function restoreLightingStyle()
	for prop, record in pairs(HiddenOriginal) do
		if record.value ~= nil then
			trySet(Lighting, prop, record.value)
		end
	end
	HiddenOriginal = {}
	LastStyleKey = nil
end

------------------------------------------------------------------
-- 计算目标值：原始画面 ←(强度)→ 滤镜预设，再叠加手动调节
------------------------------------------------------------------
local WARM, COOL = rgb(255, 210, 160), rgb(170, 200, 255)
local function temperatureTint(t)
	if t >= 0 then
		return WHITE:Lerp(WARM, t)
	end
	return WHITE:Lerp(COOL, -t)
end

local function computeTargets()
	local preset = Presets[State.Preset]
	local k = State.Intensity
	local T = { Lighting = {}, Effects = {}, Atmosphere = nil, ClockTime = nil }

	for prop, value in pairs(preset.Lighting) do
		local base = Original[prop]
		if base ~= nil then
			T.Lighting[prop] = lerpValue(base, value, k)
		end
	end
	local exposure = (T.Lighting.ExposureCompensation or Original.ExposureCompensation or 0) + State.Exposure
	T.Lighting.ExposureCompensation = math.clamp(exposure, -3, 3)
	T.Lighting.GlobalShadows = State.Shadows and not preset.NoShadows

	if preset.ClockTime and not State.KeepTime and k >= 0.35 then
		T.ClockTime = preset.ClockTime
	end

	for key, neutral in pairs(NEUTRAL) do
		local source = preset[key] or {}
		local out = {}
		for prop, neutralValue in pairs(neutral) do
			local presetValue = source[prop]
			if presetValue == nil then
				presetValue = neutralValue
			end
			out[prop] = lerpValue(neutralValue, presetValue, k)
		end
		T.Effects[key] = out
	end

	local bloom, cc = T.Effects.Bloom, T.Effects.ColorCorrection
	local rays, dof = T.Effects.SunRays, T.Effects.DepthOfField
	bloom.Intensity = bloom.Intensity * State.BloomMul
	cc.Contrast = math.clamp(cc.Contrast + State.Contrast, -1, 1)
	cc.Saturation = math.clamp(cc.Saturation + State.Saturation, -1, 1)
	cc.TintColor = mulColor(cc.TintColor, temperatureTint(State.Temperature))
	if not State.SunRays then
		rays.Intensity = 0
	end
	if not State.DepthOfField then
		dof.FarIntensity = 0
		dof.NearIntensity = 0
	end

	if preset.Atmosphere then
		if Atmos.Mode == "atmos" and Atmos.Original then
			local atmosphere = {}
			for _, prop in ipairs(ATMOS_PROPS) do
				local base, presetValue = Atmos.Original[prop], preset.Atmosphere[prop]
				if base ~= nil and presetValue ~= nil then
					atmosphere[prop] = lerpValue(base, presetValue, k)
				end
			end
			T.Atmosphere = atmosphere
		elseif Atmos.Mode == "fog" and Original.FogColor then
			T.Lighting.FogColor = Original.FogColor:Lerp(preset.Atmosphere.Color, 0.55 * k)
		end
	end
	return T
end

------------------------------------------------------------------
-- 核心：应用 / 开启 / 关闭 / 立即还原
------------------------------------------------------------------
local function apply(duration)
	local preset = Presets[State.Preset]
	if not State.Enabled or not preset then
		return
	end
	duration = duration or 0
	local T = computeTargets()
	LastTargets = T
	TransitionUntil = os.clock() + duration + 0.2
	ensureEffects()

	for prop in pairs(T.Lighting) do
		Modified[prop] = true
	end
	tweenProps(Lighting, T.Lighting, duration)

	if T.ClockTime then
		Modified.ClockTime = true
		tweenClock(T.ClockTime, duration)
	elseif Modified.ClockTime then
		Modified.ClockTime = nil
		if Original.ClockTime then
			tweenClock(Original.ClockTime, duration)
		end
	end

	for key, inst in pairs(Effects) do
		local props = T.Effects[key]
		local active = true
		if key == "Bloom" or key == "SunRays" then
			active = props.Intensity > 0.001
		elseif key == "DepthOfField" then
			active = props.FarIntensity > 0.001 or props.NearIntensity > 0.001
		end
		setEffectActive(key, inst, active, duration)
		tweenProps(inst, props, duration)
	end

	if T.Atmosphere and Atmos.Instance then
		tweenProps(Atmos.Instance, T.Atmosphere, duration)
	end

	local styleKey = (preset.Style or "Realistic") .. (preset.Performance and "-perf" or "")
	if styleKey ~= LastStyleKey then
		LastStyleKey = styleKey
		applyLightingStyle(preset)
	end

	updateOverlays(duration)
end

local function enable(id, duration)
	if not Presets[id] then
		id = PresetOrder[1]
	end
	CleanupToken = nil -- 取消尚未执行的关闭清理
	if not State.Enabled then
		if next(Modified) == nil then
			snapshot()
		end
		if Atmos.Mode == "none" then
			setupAtmosphere()
		end
		State.Enabled = true
		scanGameEffects()
	end
	State.Preset = id
	apply(duration)
end

local function disable(duration)
	if not State.Enabled then
		return
	end
	State.Enabled = false
	duration = duration or 0
	LastTargets = nil
	TransitionUntil = os.clock() + duration + 0.2

	local restore = {}
	for prop in pairs(Modified) do
		if prop ~= "ClockTime" and Original[prop] ~= nil then
			restore[prop] = Original[prop]
		end
	end
	tweenProps(Lighting, restore, duration)
	if Modified.ClockTime and Original.ClockTime then
		tweenClock(Original.ClockTime, duration)
	end

	for key, inst in pairs(Effects) do
		tweenProps(inst, NEUTRAL[key], duration)
		setEffectActive(key, inst, false, duration)
	end
	if Atmos.Instance and Atmos.Original then
		tweenProps(Atmos.Instance, Atmos.Original, duration)
	end
	restoreLightingStyle()
	updateOverlays(duration)

	local token = {}
	CleanupToken = token
	task.delay(duration + 0.1, function()
		if CleanupToken ~= token or State.Enabled then
			return
		end
		CleanupToken = nil
		for _, inst in pairs(Effects) do
			pcall(function()
				inst:Destroy()
			end)
		end
		Effects = {}
		if Atmos.Created and Atmos.Instance then
			pcall(function()
				Atmos.Instance:Destroy()
			end)
		end
		Atmos = { Mode = "none" }
		restoreGameEffects()
		Modified = {}
	end)
end

local function restoreNow()
	CleanupToken = nil
	for tween in pairs(ActiveTweens) do
		pcall(function()
			tween:Cancel()
		end)
	end
	ActiveTweens = {}
	for prop in pairs(Modified) do
		if Original[prop] ~= nil then
			trySet(Lighting, prop, Original[prop])
		end
	end
	State.Enabled = false
	LastTargets = nil
	for _, inst in pairs(Effects) do
		pcall(function()
			inst:Destroy()
		end)
	end
	Effects = {}
	if Atmos.Instance then
		if Atmos.Created then
			pcall(function()
				Atmos.Instance:Destroy()
			end)
		elseif Atmos.Original then
			for prop, value in pairs(Atmos.Original) do
				trySet(Atmos.Instance, prop, value)
			end
		end
	end
	Atmos = { Mode = "none" }
	restoreGameEffects()
	restoreLightingStyle()
	Modified = {}
end

------------------------------------------------------------------
-- 控制面板 UI
------------------------------------------------------------------
local Theme = {
	Bg = rgb(14, 15, 22),
	Panel = rgb(21, 23, 33),
	Item = rgb(29, 32, 45),
	ItemHi = rgb(39, 43, 60),
	Stroke = rgb(52, 57, 78),
	Text = rgb(238, 240, 250),
	Sub = rgb(142, 149, 176),
	DefaultAccent = rgb(124, 140, 255),
	Accent = rgb(124, 140, 255),
}

local selectPreset, refreshUI, setVisible, destroy, unload, resetAdjust
local API

local function new(className, props, children)
	local inst = Instance.new(className)
	local parent = nil
	for key, value in pairs(props or {}) do
		if key == "Parent" then
			parent = value
		else
			inst[key] = value
		end
	end
	for _, child in ipairs(children or {}) do
		child.Parent = inst
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function corner(radius)
	return new("UICorner", { CornerRadius = UDim.new(0, radius) })
end

local function stroke(color, thickness, transparency)
	return new("UIStroke", {
		Color = color,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

local function uiTween(inst, duration, props, style, direction)
	local tween = TweenService:Create(
		inst,
		TweenInfo.new(duration, style or Enum.EasingStyle.Quint, direction or Enum.EasingDirection.Out),
		props
	)
	tween:Play()
	return tween
end

local AccentHooks = {}
local function onAccent(fn)
	table.insert(AccentHooks, fn)
	fn(Theme.Accent, true)
end

local function accentProp(inst, prop)
	onAccent(function(color, instant)
		if instant then
			inst[prop] = color
		else
			uiTween(inst, 0.35, { [prop] = color })
		end
	end)
	return inst
end

local function setAccent(color)
	Theme.Accent = color
	for _, fn in ipairs(AccentHooks) do
		pcall(fn, color, false)
	end
end

local function getGuiParent()
	if type(gethui) == "function" then
		local ok, container = pcall(gethui)
		if ok and typeof(container) == "Instance" then
			return container
		end
	end
	local ok, coreGui = pcall(function()
		local cg = game:GetService("CoreGui")
		local probe = Instance.new("Folder")
		probe.Parent = cg
		probe:Destroy()
		return cg
	end)
	if ok and coreGui then
		return coreGui
	end
	return LocalPlayer:WaitForChild("PlayerGui")
end

local Gui = new("ScreenGui", {
	Name = "NebulaShaderUI",
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 50,
})
pcall(function()
	if syn and syn.protect_gui then
		syn.protect_gui(Gui)
	end
end)
Gui.Parent = getGuiParent()

local PANEL_W, PANEL_H = 352, 476

local Main = new("Frame", {
	Name = "Main",
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 72, 0.5, 0),
	Size = UDim2.fromOffset(PANEL_W, PANEL_H),
	BackgroundColor3 = Theme.Bg,
	BorderSizePixel = 0,
	Active = true,
	ClipsDescendants = true,
	Visible = Config.ShowGUI ~= false,
	Parent = Gui,
}, { corner(14), stroke(Theme.Stroke, 1, 0.15) })
local MainScale = new("UIScale", { Parent = Main })

accentProp(new("Frame", {
	Size = UDim2.new(1, -40, 0, 2),
	Position = UDim2.fromOffset(20, 0),
	BorderSizePixel = 0,
	Parent = Main,
}, { corner(1) }), "BackgroundColor3")

-- 标题栏
local Header = new("Frame", { Size = UDim2.new(1, 0, 0, 58), BackgroundTransparency = 1, Parent = Main })
local Logo = accentProp(new("Frame", {
	Size = UDim2.fromOffset(34, 34),
	Position = UDim2.fromOffset(14, 12),
	BorderSizePixel = 0,
	Parent = Header,
}, { corner(10) }), "BackgroundColor3")
new("TextLabel", {
	Text = "◆", Font = Enum.Font.GothamBlack, TextSize = 16, TextColor3 = Theme.Bg,
	BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = Logo,
})
new("TextLabel", {
	Text = "星云光影 Nebula", Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = Theme.Text,
	BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
	Position = UDim2.fromOffset(58, 12), Size = UDim2.new(1, -210, 0, 18), Parent = Header,
})
local StatusLabel = new("TextLabel", {
	Text = "", Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = Theme.Sub,
	BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
	Position = UDim2.fromOffset(58, 31), Size = UDim2.new(1, -210, 0, 15), Parent = Header,
})

local function headerButton(text, xOffset, width)
	return new("TextButton", {
		Text = text, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Theme.Sub, AutoButtonColor = false,
		BackgroundColor3 = Theme.Item, BorderSizePixel = 0,
		Size = UDim2.fromOffset(width or 26, 26), Position = UDim2.new(1, xOffset, 0, 16), Parent = Header,
	}, { corner(8) })
end
local PowerBtn = headerButton("", -144, 64)
PowerBtn.TextSize = 12
local MinBtn = headerButton("–", -72)
local CloseBtn = headerButton("×", -40)

-- 标签页
local TabBar = new("Frame", {
	Position = UDim2.fromOffset(14, 62), Size = UDim2.new(1, -28, 0, 34),
	BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Parent = Main,
}, { corner(10) })
local TabIndicator = new("Frame", {
	Position = UDim2.fromOffset(3, 3), Size = UDim2.new(0.5, -4, 1, -6),
	BackgroundColor3 = Theme.ItemHi, BorderSizePixel = 0, Parent = TabBar,
}, { corner(8) })
local TabButtons = {}
for i, name in ipairs({ "滤镜风格", "画面调节" }) do
	TabButtons[i] = new("TextButton", {
		Text = name, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Theme.Sub,
		BackgroundTransparency = 1, ZIndex = 2,
		Position = UDim2.new((i - 1) * 0.5, 0, 0, 0), Size = UDim2.new(0.5, 0, 1, 0), Parent = TabBar,
	})
end

local Pages = new("Frame", {
	Position = UDim2.fromOffset(0, 104), Size = UDim2.new(1, 0, 1, -134),
	BackgroundTransparency = 1, Parent = Main,
})
local function makePage()
	return new("ScrollingFrame", {
		Position = UDim2.fromOffset(14, 0), Size = UDim2.new(1, -22, 1, 0),
		BackgroundTransparency = 1, BorderSizePixel = 0,
		ScrollBarThickness = 3, ScrollBarImageColor3 = Theme.Stroke,
		CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y, Parent = Pages,
	})
end

local PresetPage = makePage()
new("UIGridLayout", {
	CellSize = UDim2.new(0.5, -10, 0, 60), CellPadding = UDim2.fromOffset(8, 8),
	SortOrder = Enum.SortOrder.LayoutOrder, Parent = PresetPage,
})
new("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 10), Parent = PresetPage })

local AdjustPage = makePage()
AdjustPage.Visible = false
new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = AdjustPage })
new("UIPadding", {
	PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 10), PaddingRight = UDim.new(0, 8), Parent = AdjustPage,
})

new("TextLabel", {
	Text = Config.ToggleKey.Name .. " 显示 / 隐藏面板  ·  v" .. VERSION,
	Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = Theme.Sub, BackgroundTransparency = 1,
	Position = UDim2.new(0, 0, 1, -28), Size = UDim2.new(1, 0, 0, 22), Parent = Main,
})

-- 滤镜按钮
local PresetButtons = {}
for index, id in ipairs(PresetOrder) do
	local preset = Presets[id]
	local button = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = Theme.Item, BorderSizePixel = 0,
		LayoutOrder = index, Parent = PresetPage,
	}, { corner(10) })
	local buttonStroke = stroke(Theme.Stroke, 1, 0.5)
	buttonStroke.Parent = button
	new("Frame", {
		Size = UDim2.new(0, 4, 1, -22), Position = UDim2.fromOffset(9, 11),
		BackgroundColor3 = preset.Accent, BorderSizePixel = 0, Parent = button,
	}, { corner(2) })
	new("TextLabel", {
		Text = preset.Name, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Theme.Text,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(21, 11), Size = UDim2.new(1, -40, 0, 18), Parent = button,
	})
	new("TextLabel", {
		Text = preset.Desc, Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = Theme.Sub,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(21, 32), Size = UDim2.new(1, -28, 0, 14), Parent = button,
	})
	local dot = new("Frame", {
		Size = UDim2.fromOffset(8, 8), Position = UDim2.new(1, -16, 0, 10),
		BackgroundColor3 = preset.Accent, BorderSizePixel = 0, Visible = false, Parent = button,
	}, { corner(4) })

	button.MouseEnter:Connect(function()
		if not (State.Enabled and State.Preset == id) then
			uiTween(button, 0.15, { BackgroundColor3 = Theme.ItemHi })
		end
	end)
	button.MouseLeave:Connect(function()
		if not (State.Enabled and State.Preset == id) then
			uiTween(button, 0.15, { BackgroundColor3 = Theme.Item })
		end
	end)
	button.Activated:Connect(function()
		selectPreset(id)
	end)
	PresetButtons[id] = { Button = button, Stroke = buttonStroke, Dot = dot }
end

-- 调节页组件
local function makeSection(order, text)
	new("TextLabel", {
		Text = text, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = Theme.Sub,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 18), LayoutOrder = order, Parent = AdjustPage,
	})
end

local function makeSlider(order, label, minValue, maxValue, value, format, onChange)
	local holder = new("Frame", {
		Size = UDim2.new(1, 0, 0, 48), BackgroundColor3 = Theme.Item, BorderSizePixel = 0,
		LayoutOrder = order, Parent = AdjustPage,
	}, { corner(10) })
	new("TextLabel", {
		Text = label, Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = Theme.Text,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -96, 0, 18), Parent = holder,
	})
	local valueLabel = accentProp(new("TextLabel", {
		Text = "", Font = Enum.Font.GothamBold, TextSize = 12, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.new(1, -84, 0, 6), Size = UDim2.fromOffset(72, 18), Parent = holder,
	}), "TextColor3")
	local track = new("Frame", {
		Position = UDim2.fromOffset(12, 32), Size = UDim2.new(1, -24, 0, 5),
		BackgroundColor3 = Theme.Stroke, BorderSizePixel = 0, Parent = holder,
	}, { corner(3) })
	local fill = accentProp(new("Frame", {
		Size = UDim2.new(0, 0, 1, 0), BorderSizePixel = 0, Parent = track,
	}, { corner(3) }), "BackgroundColor3")
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(13, 13),
		BackgroundColor3 = WHITE, BorderSizePixel = 0, ZIndex = 2, Parent = track,
	}, { corner(7) })
	local hitbox = new("TextButton", {
		Text = "", BackgroundTransparency = 1, ZIndex = 3,
		Position = UDim2.fromOffset(4, 22), Size = UDim2.new(1, -8, 0, 26), Parent = holder,
	})

	local current = value
	local function render()
		local alpha = (current - minValue) / (maxValue - minValue)
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		knob.Position = UDim2.new(alpha, 0, 0.5, 0)
		valueLabel.Text = format(current)
	end
	local function setFromX(x)
		local width = track.AbsoluteSize.X
		if width <= 0 then
			return
		end
		local alpha = math.clamp((x - track.AbsolutePosition.X) / width, 0, 1)
		local v = math.floor((minValue + (maxValue - minValue) * alpha) * 100 + 0.5) / 100
		if v ~= current then
			current = v
			render()
			onChange(v)
		end
	end

	local dragging = false
	hitbox.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			dragging = true
			AdjustPage.ScrollingEnabled = false
			setFromX(input.Position.X)
		end
	end)
	bind(UserInputService.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
			setFromX(input.Position.X)
		end
	end))
	bind(UserInputService.InputEnded:Connect(function(input)
		local t = input.UserInputType
		if dragging and (t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch) then
			dragging = false
			AdjustPage.ScrollingEnabled = true
		end
	end))
	render()
	return {
		Set = function(v)
			current = math.clamp(v, minValue, maxValue)
			render()
		end,
	}
end

local function makeToggle(order, label, desc, value, onChange)
	local holder = new("TextButton", {
		Text = "", AutoButtonColor = false, Size = UDim2.new(1, 0, 0, 48),
		BackgroundColor3 = Theme.Item, BorderSizePixel = 0, LayoutOrder = order, Parent = AdjustPage,
	}, { corner(10) })
	new("TextLabel", {
		Text = label, Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = Theme.Text,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(12, 7), Size = UDim2.new(1, -72, 0, 18), Parent = holder,
	})
	new("TextLabel", {
		Text = desc, Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = Theme.Sub,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(12, 26), Size = UDim2.new(1, -72, 0, 14), Parent = holder,
	})
	local switch = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(38, 20),
		BackgroundColor3 = Theme.Stroke, BorderSizePixel = 0, Parent = holder,
	}, { corner(10) })
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 2, 0.5, 0), Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = switch,
	}, { corner(8) })

	local state = value
	local function render(instant)
		local position = state and UDim2.new(1, -18, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
		local color = state and Theme.Accent or Theme.Stroke
		if instant then
			knob.Position = position
			switch.BackgroundColor3 = color
		else
			uiTween(knob, 0.22, { Position = position })
			uiTween(switch, 0.22, { BackgroundColor3 = color })
		end
	end
	onAccent(function(_, instant)
		render(instant)
	end)
	holder.Activated:Connect(function()
		state = not state
		render(false)
		onChange(state)
	end)
	return {
		Set = function(v)
			state = v
			render(false)
		end,
	}
end

local function makeButtonRow(order, buttons)
	local row = new("Frame", {
		Size = UDim2.new(1, 0, 0, 38), BackgroundTransparency = 1, LayoutOrder = order, Parent = AdjustPage,
	})
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder, Parent = row,
	})
	for i, info in ipairs(buttons) do
		local button = new("TextButton", {
			Text = info.Text, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = info.Color or Theme.Text,
			BackgroundColor3 = Theme.Item, BorderSizePixel = 0, AutoButtonColor = true, LayoutOrder = i,
			Size = UDim2.new(1 / #buttons, -4, 1, 0), Parent = row,
		}, { corner(10), stroke(info.Color or Theme.Stroke, 1, 0.55) })
		button.Activated:Connect(info.Callback)
	end
end

local function fmtPercent(v)
	return math.floor(v * 100 + 0.5) .. "%"
end
local function fmtSigned(v)
	local n = math.floor(v * 100 + 0.5)
	if n > 0 then
		return "+" .. n
	end
	return tostring(n)
end
local function fmtExposure(v)
	if v > 0 then
		return string.format("+%.2f", v)
	end
	return string.format("%.2f", v)
end
local function fmtTemperature(v)
	local n = math.floor(math.abs(v) * 100 + 0.5)
	if n == 0 then
		return "中性"
	end
	return (v > 0 and "暖 " or "冷 ") .. n
end

local Sliders, Toggles = {}, {}
makeSection(1, "画面调节")
Sliders.Intensity = makeSlider(2, "滤镜强度", 0, 1, State.Intensity, fmtPercent, function(v)
	State.Intensity = v
	apply(0)
end)
Sliders.Exposure = makeSlider(3, "曝光", -1, 1, 0, fmtExposure, function(v)
	State.Exposure = v
	apply(0)
end)
Sliders.Contrast = makeSlider(4, "对比度", -0.5, 0.5, 0, fmtSigned, function(v)
	State.Contrast = v
	apply(0)
end)
Sliders.Saturation = makeSlider(5, "饱和度", -0.5, 0.5, 0, fmtSigned, function(v)
	State.Saturation = v
	apply(0)
end)
Sliders.Temperature = makeSlider(6, "色温", -1, 1, 0, fmtTemperature, function(v)
	State.Temperature = v
	apply(0)
end)
Sliders.Bloom = makeSlider(7, "泛光强度", 0, 2, 1, fmtPercent, function(v)
	State.BloomMul = v
	apply(0)
end)

makeSection(8, "效果开关")
Toggles.DepthOfField = makeToggle(9, "景深模糊", "远景虚化，更有电影感", State.DepthOfField, function(v)
	State.DepthOfField = v
	apply(0.4)
end)
Toggles.SunRays = makeToggle(10, "阳光射线", "看向太阳时的丁达尔光束", State.SunRays, function(v)
	State.SunRays = v
	apply(0.4)
end)
Toggles.Shadows = makeToggle(11, "全局阴影", "关闭可提升低配设备帧率", State.Shadows, function(v)
	State.Shadows = v
	apply(0)
end)
Toggles.Vignette = makeToggle(12, "暗角", "画面四周轻微压暗，聚焦中心", State.Vignette, function(v)
	State.Vignette = v
	updateOverlays(0.4)
end)
Toggles.Letterbox = makeToggle(13, "电影黑边", "上下黑边，适合截图 / 录屏", State.Letterbox, function(v)
	State.Letterbox = v
	updateOverlays(0.4)
end)

makeSection(14, "兼容选项")
Toggles.Lock = makeToggle(15, "锁定光影", "游戏改动光照时自动改回", State.Lock, function(v)
	State.Lock = v
	if v and State.Enabled then
		scanGameEffects()
		apply(0)
	end
end)
Toggles.KeepTime = makeToggle(16, "保持游戏时间", "不使用滤镜自带的昼夜时间", State.KeepTime, function(v)
	State.KeepTime = v
	apply(Config.TransitionTime)
end)
makeButtonRow(17, {
	{ Text = "重置调节", Callback = function() resetAdjust() end },
	{ Text = "卸载脚本", Color = rgb(255, 110, 110), Callback = function() unload() end },
})

-- 悬浮按钮（手机端打开面板 / 可拖动）
local Float = new("TextButton", {
	Name = "Float", Text = "◆", Font = Enum.Font.GothamBlack, TextSize = 18, AutoButtonColor = false,
	AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 14, 0.5, 0), Size = UDim2.fromOffset(44, 44),
	BackgroundColor3 = Theme.Bg, BorderSizePixel = 0, Parent = Gui,
}, { corner(22) })
accentProp(Float, "TextColor3")
local FloatStroke = stroke(Theme.Accent, 2, 0)
FloatStroke.Parent = Float
accentProp(FloatStroke, "Color")

------------------------------------------------------------------
-- UI 逻辑
------------------------------------------------------------------
local BaseScale = 1
local function updateScale()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local viewport = camera.ViewportSize
	BaseScale = math.clamp(math.min(viewport.X / 1100, viewport.Y / 640), 0.6, 1)
	MainScale.Scale = BaseScale
end
updateScale()
if workspace.CurrentCamera then
	bind(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale))
end

setVisible = function(visible)
	if visible then
		Main.Visible = true
		MainScale.Scale = BaseScale * 0.94
		uiTween(MainScale, 0.28, { Scale = BaseScale }, Enum.EasingStyle.Back)
	else
		Main.Visible = false
	end
end

local function showTab(index)
	PresetPage.Visible = index == 1
	AdjustPage.Visible = index == 2
	uiTween(TabIndicator, 0.25, {
		Position = index == 1 and UDim2.fromOffset(3, 3) or UDim2.new(0.5, 1, 0, 3),
	})
	for i, button in ipairs(TabButtons) do
		button.TextColor3 = (i == index) and Theme.Text or Theme.Sub
	end
end

refreshUI = function()
	local preset = Presets[State.Preset]
	if State.Enabled and preset then
		StatusLabel.Text = "当前：" .. preset.Name .. " · " .. preset.Desc
		PowerBtn.Text = "已开启"
		PowerBtn.TextColor3 = Theme.Bg
		uiTween(PowerBtn, 0.25, { BackgroundColor3 = preset.Accent })
		setAccent(preset.Accent)
	else
		StatusLabel.Text = "滤镜已关闭 · 原始画面"
		PowerBtn.Text = "已关闭"
		PowerBtn.TextColor3 = Theme.Sub
		uiTween(PowerBtn, 0.25, { BackgroundColor3 = Theme.Item })
		setAccent(Theme.DefaultAccent)
	end
	for id, entry in pairs(PresetButtons) do
		local active = State.Enabled and State.Preset == id
		entry.Stroke.Color = active and Presets[id].Accent or Theme.Stroke
		entry.Stroke.Transparency = active and 0 or 0.5
		entry.Stroke.Thickness = active and 1.5 or 1
		entry.Dot.Visible = active
		uiTween(entry.Button, 0.2, { BackgroundColor3 = active and Theme.ItemHi or Theme.Item })
	end
end

selectPreset = function(id)
	if not Presets[id] then
		return
	end
	if State.Enabled and State.Preset == id then
		return
	end
	enable(id, Config.TransitionTime)
	refreshUI()
end

resetAdjust = function()
	State.Intensity = Config.Intensity
	State.Exposure, State.Contrast, State.Saturation, State.Temperature, State.BloomMul = 0, 0, 0, 0, 1
	Sliders.Intensity.Set(State.Intensity)
	Sliders.Exposure.Set(0)
	Sliders.Contrast.Set(0)
	Sliders.Saturation.Set(0)
	Sliders.Temperature.Set(0)
	Sliders.Bloom.Set(1)
	apply(0.4)
end

unload = function()
	Main.Visible = false
	Float.Visible = false
	disable(0.6)
	task.delay(0.75, function()
		if destroy then
			destroy()
		end
	end)
end

PowerBtn.Activated:Connect(function()
	if State.Enabled then
		disable(Config.TransitionTime)
	else
		enable(State.Preset, Config.TransitionTime)
	end
	refreshUI()
end)

local minimized = false
MinBtn.Activated:Connect(function()
	minimized = not minimized
	uiTween(Main, 0.3, { Size = UDim2.fromOffset(PANEL_W, minimized and 58 or PANEL_H) })
end)
CloseBtn.Activated:Connect(function()
	setVisible(false)
end)
for i, button in ipairs(TabButtons) do
	button.Activated:Connect(function()
		showTab(i)
	end)
end
for _, button in ipairs({ MinBtn, CloseBtn }) do
	button.MouseEnter:Connect(function()
		uiTween(button, 0.15, { BackgroundColor3 = Theme.ItemHi, TextColor3 = Theme.Text })
	end)
	button.MouseLeave:Connect(function()
		uiTween(button, 0.15, { BackgroundColor3 = Theme.Item, TextColor3 = Theme.Sub })
	end)
end

-- 拖动面板
do
	local dragging, dragStart, startPos = false, nil, nil
	Header.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			dragging, dragStart, startPos = true, input.Position, Main.Position
			local connection
			connection = input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
					connection:Disconnect()
				end
			end)
		end
	end)
	bind(UserInputService.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
			local delta = input.Position - dragStart
			Main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
		end
	end))
end

-- 拖动悬浮按钮（轻点 = 打开 / 隐藏面板）
do
	local dragging, moved, dragStart, startPos = false, false, nil, nil
	Float.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			dragging, moved, dragStart, startPos = true, false, input.Position, Float.Position
			local connection
			connection = input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
					connection:Disconnect()
					if not moved then
						setVisible(not Main.Visible)
					end
				end
			end)
		end
	end)
	bind(UserInputService.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
			local delta = input.Position - dragStart
			if delta.Magnitude > 6 then
				moved = true
			end
			if moved then
				Float.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
			end
		end
	end))
end

-- 快捷键
bind(UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Config.ToggleKey then
		setVisible(not Main.Visible)
	end
end))

------------------------------------------------------------------
-- 兼容：锁定光影 / 特效被删除时自动修复
------------------------------------------------------------------
bind(Lighting.Changed:Connect(function(prop)
	if not (State.Enabled and State.Lock and LastTargets) then
		return
	end
	if os.clock() < TransitionUntil then
		return
	end
	local target
	if prop == "ClockTime" then
		target = LastTargets.ClockTime
	else
		target = LastTargets.Lighting[prop]
	end
	if target == nil then
		return
	end
	local current = tryGet(Lighting, prop)
	if current ~= nil and not approxEqual(current, target) then
		trySet(Lighting, prop, target)
	end
end))

bind(Lighting.ChildAdded:Connect(function(child)
	if State.Enabled and Config.OverrideGameEffects then
		task.defer(overrideGameEffect, child)
	end
end))

task.spawn(function()
	while Alive do
		task.wait(1.5)
		if Alive and State.Enabled and os.clock() > TransitionUntil then
			local healed = ensureEffects()
			if Atmos.Mode == "atmos" and (not Atmos.Instance or Atmos.Instance.Parent ~= Lighting) then
				Atmos = { Mode = "none" }
				setupAtmosphere()
				healed = true
			end
			if State.Lock then
				scanGameEffects()
				apply(0)
			elseif healed then
				apply(0)
			end
		end
	end
end)

------------------------------------------------------------------
-- 卸载 & 对外接口
------------------------------------------------------------------
destroy = function()
	if not Alive then
		return
	end
	Alive = false
	restoreNow()
	for _, connection in ipairs(Connections) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	Connections = {}
	pcall(function()
		Gui:Destroy()
	end)
	pcall(function()
		OverlayGui:Destroy()
	end)
	if ENV.__NebulaShader == API then
		ENV.__NebulaShader = nil
		ENV.NebulaShader = nil
	end
end

API = {
	Version = VERSION,
	Presets = PresetOrder,
	SetPreset = function(id)
		selectPreset(id)
	end,
	Enable = function(id)
		enable(id or State.Preset, Config.TransitionTime)
		refreshUI()
	end,
	Disable = function()
		disable(Config.TransitionTime)
		refreshUI()
	end,
	SetIntensity = function(v)
		State.Intensity = math.clamp(tonumber(v) or 1, 0, 1)
		Sliders.Intensity.Set(State.Intensity)
		apply(0.3)
	end,
	Toggle = function()
		setVisible(not Main.Visible)
	end,
	Destroy = function()
		destroy()
	end,
}
ENV.NebulaShader = API
ENV.__NebulaShader = API

------------------------------------------------------------------
-- 启动
------------------------------------------------------------------
showTab(1)
refreshUI()
if Config.DefaultPreset ~= "none" and Presets[Config.DefaultPreset] then
	enable(Config.DefaultPreset, Config.TransitionTime)
	refreshUI()
end

if Config.Notifications ~= false then
	task.spawn(function()
		local isMobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		local text = isMobile and "点击屏幕左侧 ◆ 按钮打开面板" or ("按 " .. Config.ToggleKey.Name .. " 显示 / 隐藏面板")
		for _ = 1, 5 do
			local ok = pcall(function()
				StarterGui:SetCore("SendNotification", {
					Title = "星云光影 v" .. VERSION,
					Text = text,
					Duration = 5,
				})
			end)
			if ok then
				break
			end
			task.wait(1)
		end
	end)
end

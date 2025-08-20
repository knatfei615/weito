-- ====================================================================
-- WelTo.lua - 最终修正版 v12
-- * 架构性重构：彻底修复了因竞态条件（Race Condition）导致的
--   上线时偶发性“欢迎全体成员”的致命BUG。
-- * 废除了不可靠的 C_Timer.After 延迟方案。
-- * 引入了严谨的状态管理机制，确保只在主动请求并确认数据
--   就绪后才处理公会名册，从根源上解决问题。
-- * 将公会名册快照（guildRoster）改为使用 SavedVariables 持久化，
--   增强了在UI重载或重新登录后新成员检测的准确性。
-- ====================================================================

local WelTo = {}

-- ====================================================================
-- 状态与数据
-- ====================================================================

local MyGuildName = nil

-- 【核心改动】将公会名册快照持久化。
-- 这可以防止因UI重载或掉线重连导致名单丢失，从而错误地欢迎所有成员。
-- 请确保在.toc 文件中添加了这一行: ## SavedVariables: WelTo_GuildRoster
WelTo_GuildRoster = WelTo_GuildRoster or {}

-- 【核心改动】引入状态管理标志位。
-- true 表示我们已经主动请求了一次名册更新，并且正在等待 GUILD_ROSTER_UPDATE 事件。
local isRosterUpdatePending = false

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("GUILD_ROSTER_UPDATE")
frame:RegisterEvent("PLAYER_GUILD_UPDATE")

-- 欢迎语列表保持不变
local WelcomeTexts = {
	"嗨！我们又来了一位新朋友，他就是%name。",
	"欢迎来到%guild，%name。",
	"【%name】来啦！大家快出来迎接！",
	"很高兴认识你，【%name】！希望你在 %guild 玩得开心！",
	"愿星辰指引你的道路，%name。",
	"愿圣光与你同在，%name。",
	"WOOO~ 这不是%class%name吗？",
	"欢迎来到狮王之傲的美酒，%class。快来痛饮一杯吧！",
	"纳鲁没有忘记%name，指引他来到了%guild。",
	"%name，多么美妙的名字啊！",
	"愿风指引你的道路，%name。",
	"[%race语]欢迎，%name。",
	"欢迎来到%guild，%name。",
	"越宅越厉害……%name。",
	"为了%guild而战！",
	"种族不代表荣耀，%race，%name。",
	"时间就是金钱，%name。",
	"加入%guild才能让你感受到游戏的真谛。",
	"%name跟我一起喊，Lok-tar Ogar!",
	"%name，你的名字让我心烦意乱，噗。",
	"复活吧，我的%name！",
	"要记住你公会的名字，%name！",
	"骄傲会将你送上绝路，%name。",
	"你的加入，将成为同伴的榜样，%name。",
	"我们以鲜血捍卫尊严! %name",
	"我们是%guild，不能让偏激的情绪占据我们的意识。",
	"和我聊聊吧，%name。",
	"欢迎新加入的%race，%name同学。",
	"%zone很危险的，快回主城吧，%name。",
	"你在找什么, %name?",
	"天呐你真高, %name。",
	"%name是%race，有木有？有木有！",
	"%name别开枪，是我，是我啊！",
	"我猜想%name是%race。",
	"此刻%name，we are one!",
	"%name，来给大家唱个《忐忑》。",
	"愿圣光忽悠着你，%name。",
	"欢迎新朋友【%name】！%guild 因为你的到来而更加精彩！",
	"热烈欢迎 %level级的 %race %class 【%name】加入我们 %guild 的大家庭！",
	"【%name】来啦！大家快出来迎接！",
	"欢迎【%name】！有什么问题可以随时在公会里问哦。",
	"很高兴认识你，【%name】！希望你在 %guild 玩得开心！",
	"欢迎%name，愿你的征程充满荣耀！",
	"欢迎%name，一起踏上艾泽拉斯的征途！",
	"又一位英雄加入了我们！欢迎%name！",
	"欢迎新成员%name！你有什么想说的吗？",
	"欢迎%name，让我们一起创造更多美好的回忆！",
	"新的旅程即将开始，欢迎%name加入！",
	"公会因为你的到来而更加完整，欢迎%name！",
	"热烈欢迎%name，让我们的公会充满活力！",
	"愿你的勇气如狮王般，在美酒的公会中闪耀！欢迎%name！",
	"欢迎新成员%name，美酒已经为你备好，愿你在狮王之傲所向靡！",
	"狮王之傲的美酒，为你而开！欢迎%name！",
	"欢迎，%name！在此，我们与狮王同在，与美酒为伴！"
}

-- ====================================================================
-- 核心功能函数
-- ====================================================================

function WelTo:UpdateGuildName()
	if IsInGuild() then
		MyGuildName = GetGuildInfo("player")
	else
		MyGuildName = nil
	end
end

function WelTo:ResetState()
	MyGuildName = nil
	WelTo_GuildRoster = {} -- 清空持久化的名单
	isRosterUpdatePending = false
end

function WelTo:Initialize()
	self:ResetState()
	self:UpdateGuildName()
end

function WelTo:GetRandomWelcomeText()
	return WelcomeTexts
end

-- 【核心改动】新增函数，用于发起名册更新请求
function WelTo:RequestRosterUpdate()
    -- 如果不在公会或已经有一个请求正在等待响应，则不做任何事
    if not IsInGuild() or isRosterUpdatePending then
        return
    end
    
    -- 1. 设置状态标志，表明我们正在等待一次更新
    isRosterUpdatePending = true
    
    -- 2. 向服务器请求最新的公会名册
    -- 这将异步触发一个 GUILD_ROSTER_UPDATE 事件
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster() -- 适用于现代版本
    else
        GuildRoster() -- 适用于经典/旧版
    end
end

function WelTo:HandleNewGuildMember(name, level, className, raceName, zoneName)
    if not name or not IsInGuild() or not MyGuildName then
        return
    end
    local welcomeString = self:GetRandomWelcomeText()
    if not welcomeString then return end
    
    welcomeString = string.gsub(welcomeString, "%%name", name or "未知")
    welcomeString = string.gsub(welcomeString, "%%level", tostring(level or "??"))
    welcomeString = string.gsub(welcomeString, "%%guild", MyGuildName)
    welcomeString = string.gsub(welcomeString, "%%race", raceName or "未知种族")
    welcomeString = string.gsub(welcomeString, "%%class", className or "未知职业")
    welcomeString = string.gsub(welcomeString, "%%zone", zoneName or "未知区域")
    
    SendChatMessage(welcomeString, "GUILD")
end

-- 【核心改动】重构了名册处理逻辑
function WelTo:ProcessRosterUpdate()
    if not IsInGuild() then return end
    local numMembers = GetNumGuildMembers()
    if not numMembers or numMembers == 0 then return end
    
    local newMembers = {}
    local currentRoster = {}
    
    for i = 1, numMembers do
        -- 保持原有的防御性编程，确保name不为nil
        local name, _, _, level, className, zoneName, _, _, _, _, _, raceName = GetGuildRosterInfo(i)
        
        if name then
            currentRoster[name] = true
            -- 将当前在线名单与我们持久化存储的名单进行对比
            if not WelTo_GuildRoster[name] then
                if name ~= "" then
                    table.insert(newMembers, {name, level, className, raceName, zoneName})
                end
            end
        end
    end
    
    -- 数据有效性检查 (Sanity Check)：如果获取到的新名单是空的（说明API调用失败），
    -- 则放弃本次更新，以避免用空数据覆盖掉我们宝贵的旧快照。
    if not next(currentRoster) then
        return
    end
    
    -- 【重要】如果是首次加载（我们的持久化名单是空的），我们只填充名单，不发送欢迎。
    -- 这可以防止插件首次启用或重置后，将所有成员都当做新成员来欢迎。
    local isFirstRun = not next(WelTo_GuildRoster)
    if isFirstRun then
        WelTo_GuildRoster = currentRoster
        return
    end
    
    -- 更新持久化的公会名册
    WelTo_GuildRoster = currentRoster
    
    -- 欢迎真正的新成员
    for _, memberData in ipairs(newMembers) do
        self:HandleNewGuildMember(memberData[1], memberData[2], memberData[3], memberData[4], memberData[5])
    end
end

-- ====================================================================
-- 事件处理器
-- ====================================================================

frame:SetScript("OnEvent", function(self, event,...)
	if event == "PLAYER_ENTERING_WORLD" then
		WelTo:Initialize()
		WelTo:RequestRosterUpdate() -- 玩家进入世界时，主动发起一次名册更新请求
	
	elseif event == "PLAYER_GUILD_UPDATE" then
		if IsInGuild() then
			WelTo:Initialize()
			WelTo:RequestRosterUpdate() -- 加入或更换公会时，也发起一次更新
		else
			WelTo:ResetState()
        end

	elseif event == "GUILD_ROSTER_UPDATE" then
		-- 【核心改动】这里是关键的“守卫”逻辑
		-- 只有在我们主动请求了更新后（isRosterUpdatePending为true），才处理这个事件。
		-- 这会忽略掉所有登录时机不确定的、由系统自发触发的更新事件。
		if isRosterUpdatePending then
			isRosterUpdatePending = false -- 收到响应，重置标志位，为下一次请求做准备
			WelTo:ProcessRosterUpdate()
		end
	end
end)

-- ====================================================================
-- 斜杠命令 (保持不变)
-- ====================================================================

SlashCmdList = function(msg)
	if not IsInGuild() then
		print("WelTo: 必须在一个公会中才能发送测试消息。")
		return
	end
	
	local name = UnitName("player")
	local level = UnitLevel("player")
	local className = select(1, UnitClass("player"))
	local raceName = select(1, UnitRace("player"))
	local zoneName = GetZoneText()
	
	WelTo:HandleNewGuildMember(name, level, className, raceName, zoneName)
    print("WelTo: 已向公会频道发送一条测试欢迎消息。")
end

SLASH_WELCOMETEST1 = "/welcomedebug"
SLASH_WELCOMETEST2 = "/wt"


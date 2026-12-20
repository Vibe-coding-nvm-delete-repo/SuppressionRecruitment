-- ZipUI: Suppression Recruitment registers with ZipUI with its four settings pages, keeps its slash words, opens the Zip
-- settings from the shared words, and its profile only touches the settings table (never contacts or templates).

Reset()
local Z = ZipUI
check("registered with ZipUI", Z.Suites.Registered()[1].key == "suppressionrecruitment")
for _, key in ipairs({ "message", "mail", "scan", "data" }) do
  check("the " .. key .. " page is in the settings home", Z.Hub.Has("suppressionrecruitment/" .. key))
end
check("the Profiles page is there", Z.Hub.Has("suppressionrecruitment/profiles"))
check("the old settings window is gone", SuppressionRecruitmentSettings == nil and NS.UI.OpenSettings ~= nil)
check("the main window is a ZipUI window", SuppressionRecruitmentFrame ~= nil and SuppressionRecruitmentFrame.settingsBtn ~= nil)

-- Shared words
SlashCmdList.SUPPRESSIONRECRUITMENT("settings")
check("/sr settings opens the Zip settings", OPENED == 7)
OPENED = nil
SlashCmdList.SUPPRESSIONRECRUITMENT("config")
check("/sr config still opens settings", OPENED == 7)
OPENED = nil
NS.UI.OpenSettings("scan")
check("the Change levels button opens the Scan page", OPENED == 7 and Z.Hub.want == "suppressionrecruitment/scan")
SlashCmdList.SUPPRESSIONRECRUITMENT("")
check("bare /sr opens the window", SuppressionRecruitmentFrame:IsShown())
SlashCmdList.SUPPRESSIONRECRUITMENT("lock")
check("/sr lock locks the window and saves it", SuppressionRecruitmentDB.window.locked == true)
SlashCmdList.SUPPRESSIONRECRUITMENT("scale 1.5")
check("/sr scale sizes the window", SuppressionRecruitmentDB.window.scale == 1.5)
SlashCmdList.SUPPRESSIONRECRUITMENT("nonsense")
check("an unknown word points at help", PRINTS[#PRINTS]:find("unknown command", 1, true) ~= nil)

-- Old words that still work
Reset()
local scans = 0
NS.ScanNextSlice = function() scans = scans + 1 end
SlashCmdList.SUPPRESSIONRECRUITMENT("scan")
check("/sr scan runs the next slice", scans == 1)
local resets = 0
NS.ResetSlices = function() resets = resets + 1 end
SlashCmdList.SUPPRESSIONRECRUITMENT("reset")
check("/sr reset restarts the slice plan (not the window)", resets == 1)
SlashCmdList.SUPPRESSIONRECRUITMENT("pause")
check("/sr pause pauses sending", SuppressionRecruitmentDB.paused == true)
SlashCmdList.SUPPRESSIONRECRUITMENT("resume")
check("/sr resume allows sending", SuppressionRecruitmentDB.paused == false)
SlashCmdList.SUPPRESSIONRECRUITMENT("template Hi {name}, spare a silver?")
check("/sr template sets the template record", NS.ActiveTemplate().text == "Hi {name}, spare a silver?"
  and SuppressionRecruitmentDB.settings.template == "Hi {name}, spare a silver?")
SlashCmdList.SUPPRESSIONRECRUITMENT("template reset")
check("/sr template reset goes back to the default", NS.ActiveTemplate().text == NS.DEFAULT_TEMPLATE)
PRINTS = {}
SlashCmdList.SUPPRESSIONRECRUITMENT("wipe")
check("/sr wipe asks first", PRINTS[#PRINTS]:find("wipe confirm", 1, true) ~= nil)
SlashCmdList.SUPPRESSIONRECRUITMENT("help")
check("/sr help lists Suppression Recruitment's words", table.concat(PRINTS, "\n"):find("/sr addzone", 1, true) ~= nil)

-- Profiles
Reset()
SuppressionRecruitmentDB.contacts["zed-realm"] = { name = "Zed", key = "zed-realm", status = "queued" }
SuppressionRecruitmentDB.order[1] = "zed-realm"
local active = NS.ActiveTemplate().name
SuppressionRecruitmentDB.settings.minLevel, SuppressionRecruitmentDB.settings.bandSize, SuppressionRecruitmentDB.settings.oneClickSend = 20, 9, true
SlashCmdList.SUPPRESSIONRECRUITMENT("profile save Mine")
SlashCmdList.SUPPRESSIONRECRUITMENT("profile reset")
check("profile reset: settings back to defaults", SuppressionRecruitmentDB.settings.minLevel == 1 and SuppressionRecruitmentDB.settings.bandSize == 5
  and SuppressionRecruitmentDB.settings.oneClickSend == false and SuppressionRecruitmentDB.settings.maxLevel == 60)
check("profile reset: contacts and the active template are kept", SuppressionRecruitmentDB.contacts["zed-realm"] ~= nil
  and SuppressionRecruitmentDB.order[1] == "zed-realm" and SuppressionRecruitmentDB.settings.activeTemplate == active)
SlashCmdList.SUPPRESSIONRECRUITMENT("profile load Mine")
check("profile load: settings come back", SuppressionRecruitmentDB.settings.minLevel == 20 and SuppressionRecruitmentDB.settings.bandSize == 9
  and SuppressionRecruitmentDB.settings.oneClickSend == true)

-- Settings pages write the saved settings
Reset()
local scan = BuildPage("scan")
local pages = NS.Settings.pages
pages.scan.fields.minLevel:SetText("10")
pages.scan.fields.minLevel.scripts.OnEnterPressed(pages.scan.fields.minLevel)
check("typing Min level and pressing Enter saves it", SuppressionRecruitmentDB.settings.minLevel == 10)
pages.scan.fields.minLevel:SetText("60")
pages.scan.fields.minLevel.scripts.OnEnterPressed(pages.scan.fields.minLevel)
check("Min level above Max level snaps both to 60-60", SuppressionRecruitmentDB.settings.minLevel == 60 and SuppressionRecruitmentDB.settings.maxLevel == 60 and pages.scan.fields.maxLevel:GetText() == "60")
pages.scan.fields.maxLevel:SetText("10")
pages.scan.fields.maxLevel.scripts.OnEnterPressed(pages.scan.fields.maxLevel)
check("Max level below Min level snaps both to 10-10", SuppressionRecruitmentDB.settings.minLevel == 10 and SuppressionRecruitmentDB.settings.maxLevel == 10 and pages.scan.fields.minLevel:GetText() == "10")
pages.scan.fields.bandSize:SetText("8")
scan.scripts.OnHide()
check("closing the page saves a number typed but not confirmed", SuppressionRecruitmentDB.settings.bandSize == 8)

local checks = {}
for _, f in ipairs(FRAMES) do if f.label and f.label.text and f.GetChecked and f.scripts.OnClick and f.SetCheckedTexture then checks[f.label.text] = f end end
local box = checks["Skip non-Latin names"]
check("the behaviour switches are on the Scan page", box ~= nil)
box:SetChecked(false)
box.scripts.OnClick(box)
check("a Scan switch writes SuppressionRecruitmentDB.settings", SuppressionRecruitmentDB.settings.skipNonLatin == false)

local whisper = BuildPage("message")
local editor = pages.message.box
editor:SetText("Hello {name}!")
check("typing in the Whisper box saves the active template", NS.ActiveTemplate().text == "Hello {name}!"
  and SuppressionRecruitmentDB.settings.template == "Hello {name}!")

local mail = BuildPage("mail")
pages.mail.subject:SetText("Hey")
pages.mail.body:SetText("Body {name}")
check("typing in the Mail boxes saves the active mail template", NS.ActiveMailTemplate().subject == "Hey"
  and NS.ActiveMailTemplate().body == "Body {name}")

BuildPage("data")
check("the Zones & data page loads", pages.data ~= nil)

-- Wipe reloads the open pages so their text cannot come back
whisper.shown = true
SlashCmdList.SUPPRESSIONRECRUITMENT("wipe confirm")
check("/sr wipe confirm clears the data", next(SuppressionRecruitmentDB.contacts) == nil)
check("and the open Whisper page shows the default again", editor:GetText() == NS.DEFAULT_TEMPLATE)
whisper.scripts.OnHide()
check("closing the page afterwards does not bring the old text back", NS.ActiveTemplate().text == NS.DEFAULT_TEMPLATE)

-- The build wraps the source modules in locals for a single, self-contained script.
local preview
function init(plugin)
  if not app.isUIAvailable then return end
  preview=Window.new(Monitor,Timeline,Grid,Controls,Library,Actions,Toolbar)
  local data=app.fs.joinPath(app.fs.userConfigPath,"data")
  local nested=app.fs.isFile(app.fs.joinPath(data,"animation-monitor-menu.json")) and
               app.fs.isFile(app.fs.joinPath(data,"gui.xml"))
  plugin:newCommand{
    id="AnimationMonitorToggle",title="按标签预览",
    group=nested and "animation_monitor_preview" or "view_controls",
    onclick=function()
      if preview.dlg then preview:close() else preview:open() end
    end,
    onchecked=function() return preview.dlg~=nil end
  }
end
function exit(plugin)
  if preview then preview:close() end
end

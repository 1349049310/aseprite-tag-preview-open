-- Run only in a separate demo profile, with the sample loaded from the CLI.
if app.isUIAvailable and app.fs.userConfigPath:find(".preview-profile",1,true)
   and #app.sprites==1 and app.fs.fileName(app.sprite.filename)=="Six-Tags.aseprite" then
  app.command.AnimationMonitorToggle()
  local timer
  timer=Timer{interval=240,ontick=function()
    timer:stop()
    if #app.sprites==1 and not app.sprite.isModified and app.fs.fileName(app.sprite.filename)=="Six-Tags.aseprite" then
      app.command.Exit()
    end
  end}
  timer:start()
end

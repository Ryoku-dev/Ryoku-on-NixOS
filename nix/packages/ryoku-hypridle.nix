{ hypridle }:

# 0.1.7 looks up hypr/hypridle.conf a second time while recording the root
# of its include graph, even when ryoku-idle has supplied a config via -c.
if hypridle.version != "0.1.7" then hypridle
else hypridle.overrideAttrs (old: {
  postPatch = (old.postPatch or "") + ''
    substituteInPlace src/config/ConfigManager.cpp \
      --replace-fail 'const auto mainConfigPath = getMainConfigPath();' \
                     'const auto& mainConfigPath = configCurrentPath;'
  '';
})

#!/usr/bin/env nu

# HearingToggle worker. Hammerspoon (HearingToggle.spoon/init.lua) is the single
# source of truth for the noise lifecycle: it starts/stops this worker, detects
# whether noise is running (pgrep), switches sounds, and cleans up. So this script
# only implements the persistent "loop" playback arm, invoked as:
#     nu bgnoise.nu loop <sound>
# Earlier versions carried the whole start/stop/toggle/next/prev/status CLI and
# PID-file bookkeeping here; that duplicated the loader-owned state machine and
# was pruned.

const ROOT = '/System/Library/AssetsV2/com_apple_MobileAsset_ComfortSoundsAssets'

# `formats` plugin: read MobileAssetProperties.SoundName instead of hardcoding
# machine-specific asset IDs.
def sound-assets []: nothing -> list<record> {
  glob $'($ROOT)/*.asset/Info.plist'
  | each {|info|
      let props = (
          try {
              open --raw $info
              | from plist # nu-lint-ignore: nu_parse_error
              | get -o MobileAssetProperties # nu-lint-ignore: nu_parse_error
              | default {}
            } catch {|err|
              error make {
                  msg: $"failed to read ($info): ($err.msg)"
                  label: {text: 'invalid ComfortSounds Info.plist', span: (metadata $info).span}
              }
          }
      )
      let name = ($props | get -o SoundName | default '' | into string)
      if ($name | is-empty) {
        null
      } else {
        {
          name: (normalize-sound $name)
          dir: (($info | path dirname) | path join 'AssetData')
        }
      }
    }
  | compact
}

def normalize-sound [s: string]: nothing -> string {
  let key = ($s | str lowercase | str replace --all ' ' '')
  match $key {
    'bright' => 'white'
    'balanced' => 'pink'
    'dark' => 'brown'
    'water' => 'stream'
    'whitenoise' => 'white'
    'pinknoise' => 'pink'
    'brownnoise' => 'brown'
    _ => $key
  }
}

def asset-files [s: string]: nothing -> list<string> {
  let name = (normalize-sound $s)
  let found = (sound-assets | where name == $name)
  if (($found | length) == 0) {
    let available = (sound-assets | get name | sort | uniq | str join ', ')
    error make { msg: $"unknown sound: ($s). use: ($available)" }
  }
  let dir = (($found | first).dir)
  glob $"($dir)/*" | sort
}

def loop-noise [s: string]: nothing -> nothing {
  let sound = (normalize-sound $s)
  let volume = ($env.BGNOISE_VOLUME? | default '0.45')
  let files = (asset-files $sound)

  if (which afplay | is-empty) {
    error make { msg: 'afplay not found in PATH' }
  }

  if ($files | length) == 0 {
    error make { msg: $"no audio files found for ($sound). preview the sound in System Settings first." }
  }

  while true {
    for file in $files {
      # On toggle-off / sound switches, Hammerspoon terminates this worker on
      # purpose. That also drags down the in-flight afplay child, which would
      # otherwise surface as a noisy "terminated by SIGTERM" stderr on every
      # normal F7/F8/F9 action. We ignore that expected shutdown path so the
      # console only shows genuine playback failures.
      do --ignore-errors { ^afplay -v $volume $file }
    }
  }
}

def "main loop" [sound: string = 'rain']: nothing -> nothing {
  loop-noise $sound
}

def main []: nothing -> nothing {
  print -e 'usage: bgnoise.nu loop <sound>'
  print -e '  HearingToggle.spoon/init.lua drives start/stop/cycling; this script'
  print -e '  only implements the persistent "loop" worker.'
  exit 2
}

#!/bin/zsh
# Builds the styled installer DMG: a 660x400 window with the dusk background
# (Packaging/dmg-background.tiff), Gloaming at (180, 200), Applications at
# (480, 200), 128-pt icons, no toolbar, sidebar, path bar or status bar, and the app icon
# as the volume icon. Same layout as Spectra Space's installer.
#
#   scripts/make-dmg.sh path/to/Gloaming.app path/to/Gloaming.dmg
#
# Finder writes the layout into the image's .DS_Store, so this needs a logged-in
# session and permission for the terminal to control Finder (asked once).
# Signing, notarising and stapling the DMG stay in release.sh.
set -euo pipefail
ROOT=${0:A:h:h}
APP=${1:?usage: scripts/make-dmg.sh <Gloaming.app> <out.dmg>}; APP=${APP:A}
OUT=${2:?usage: scripts/make-dmg.sh <Gloaming.app> <out.dmg>}; OUT=${OUT:A}
VOLNAME=Gloaming
# Finder is scripted by disk name, so build under a unique name (a Gloaming disk the
# user already has open would otherwise be ambiguous) and rename before detaching.
BUILDNAME=gloaming-build-$$
WORK=$ROOT/scratch/dmg-build
[[ -e $WORK ]] && { echo "$WORK exists from an earlier run; run scripts/clean.sh --apply first." >&2; exit 1; }
mkdir -p $WORK/stage/.background
# Finder only sees the disk under /Volumes; the unique name keeps it apart from any open Gloaming disk.
MNT=/Volumes/$BUILDNAME
DEV=""
cleanup() {
  # Detach by device: after the rename the mount point is no longer $MNT.
  if [[ -n $DEV ]]; then hdiutil detach $DEV -quiet -force 2>/dev/null && DEV=""; fi
  if [[ -n $DEV ]] || hdiutil info | grep -qF "$WORK/rw.dmg"; then
    echo "The build image is still attached ($DEV); leaving $WORK for scripts/clean.sh. Eject it with: hdiutil detach $DEV" >&2
  elif [[ -d $WORK ]]; then
    # Everything in $WORK is regenerated each run.
    /bin/rm -rf -- $WORK
  fi
}
trap cleanup EXIT

ditto $APP $WORK/stage/Gloaming.app
ln -s /Applications $WORK/stage/Applications
cp $ROOT/Packaging/dmg-background.tiff $WORK/stage/.background/background.tiff

# Read-write image with room for Finder's .DS_Store.
SIZE_MB=$(( $(du -sm $WORK/stage | cut -f1) + 20 ))
hdiutil create -volname $BUILDNAME -srcfolder $WORK/stage -fs HFS+ -format UDRW -megabytes $SIZE_MB \
  -ov $WORK/rw.dmg -quiet
[[ -e $MNT ]] && { echo "$MNT already exists." >&2; exit 1; }
DEV=$(hdiutil attach $WORK/rw.dmg -readwrite -noverify -noautoopen | awk -F'\t' '/\/Volumes\// {print $1}' | tr -d ' ' | head -1)
[[ -n $DEV ]] || { echo "Couldn't attach $WORK/rw.dmg" >&2; exit 1; }

osascript <<APPLESCRIPT
tell application "Finder"
  set d to disk "$BUILDNAME"
  open d
  set w to container window of d
  set current view of w to icon view
  set toolbar visible of w to false
  set statusbar visible of w to false
  set pathbar visible of w to false
  set sidebar width of w to 0
  -- bounds are the whole window: 660x400 of content plus the 28-pt title bar.
  set the bounds of w to {200, 120, 860, 548}
  set opts to the icon view options of w
  set arrangement of opts to not arranged
  set icon size of opts to 128
  set text size of opts to 13
  set label position of opts to bottom
  set shows item info of opts to false
  set background picture of opts to file ".background:background.tiff" of d
  set position of item "Gloaming.app" of d to {180, 200}
  set position of item "Applications" of d to {480, 200}
  close w
  open d
  update d without registering applications
  delay 2
  close container window of d
end tell
APPLESCRIPT

# Wait for Finder to flush the layout, then hide the helper files and set the volume icon.
for _ in {1..20}; do [[ -f $MNT/.DS_Store ]] && break; sleep 0.5; done
[[ -f $MNT/.DS_Store ]] || { echo "Finder didn't save the window layout (.DS_Store missing)." >&2; exit 1; }
SETFILE=$(xcrun -f SetFile)
# hdiutil -srcfolder leaves .VolumeIcon.icns out and Finder removes one added before
# its layout pass, so it goes in last.
cp $APP/Contents/Resources/AppIcon.icns $MNT/.VolumeIcon.icns
$SETFILE -a V $MNT/.background $MNT/.VolumeIcon.icns
$SETFILE -a C $MNT
chmod -Rf go-w $MNT || true
sync
diskutil rename $DEV $VOLNAME >/dev/null
hdiutil detach $DEV -quiet
DEV=""

hdiutil convert $WORK/rw.dmg -format UDZO -imagekey zlib-level=9 -ov -o $OUT -quiet
print "Built $OUT"

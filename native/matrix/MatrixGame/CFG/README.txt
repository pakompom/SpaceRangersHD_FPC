Robot configuration

The standalone Windows executable looks for CFG/robots.dat beside
MatrixGame.exe. When the game supplies a language, the engine looks for
CFG/<language>/robots.dat in the game installation.

If the compiled file is missing, the engine reads CFG/robots/data.txt and
CFG/robots/iface.txt. To edit the standalone configuration, leave robots.dat
out of CFG and edit these two files.

To use the bundled compiled configuration, rename robots_rename_to_use.dat
to robots.dat. You can also copy robots.dat from your game's language folder.
With a compiled configuration, CFG/robots/cfg.txt overrides the Config block
if present. An invalid robots.dat causes a load error.

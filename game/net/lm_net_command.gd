extends GSNetInput

## One tick of a player's input: the movement command, nothing else. Using and the flashlight
## are requests (reliable, rare); only what is predicted travels here.

var move: GSFpsCommand = GSFpsCommand.new()

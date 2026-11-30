extends GSPlayerFigure

## What somebody ELSE looks like: the family's default other player ([GSPlayerFigure]) at its stock side tint.
## Client only. Top level and placed every frame by `LmClient.present_frame`; see `LmPlayer.present_body`.
## The atlas letter picks the look ([member GSPlayerFigure.ATLASES], `LmAvatars`) so old documents dress alike.


func _init() -> void:
	channel = "lm.figure"

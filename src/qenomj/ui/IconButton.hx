package qenomj.ui;

import qenesis.uielements.themes.StyleDef;
import qenesis.uielements.widgets.Button;

/**
	A text-less button that shows one icon normally and another while it is held down.

	Ports `ui/elements/PanelButton.tscn` + `scripts/tex_button.gd` (the HUD Undo / Hint /
	Settings / Exit buttons swap `*_white.png` for `*_dark.png` on `button_down` and back
	on `button_up`). The swap follows `isDown`, which the engine sets on push and clears
	on release or release-outside.
**/
class IconButton extends Button {
	/** Icon resource path shown while not pressed. **/
	public var normalIcon(default, null):String;

	/** Icon resource path shown while pressed. **/
	public var pressedIcon(default, null):String;

	/**
		@param id stable element id (for the debug API).
		@param normalIcon icon path when idle, e.g. "qenomj/ui/undo_white.png".
		@param pressedIcon icon path while held, e.g. "qenomj/ui/undo_dark.png".
		@param width minimum width (Godot 48).
		@param height minimum height (Godot 45).
		@param onClick click handler.
		@param styleOverrides button look (`UiStyle.hudButton`).
	**/
	public function new(id:String, normalIcon:String, pressedIcon:String, width:Float, height:Float, onClick:Void->Void,
			styleOverrides:Array<StyleDef>) {
		super("", 0, 0, width, height, onClick, styleOverrides);
		this.id = id;
		this.localize = false;
		this.normalIcon = normalIcon;
		this.pressedIcon = pressedIcon;
		this.icon = normalIcon;
	}

	/** Swaps the icon when the pressed state changed (only on change, so idle frames do no layout). **/
	override public function update(dt:Float):Void {
		super.update(dt);
		var want = isDown ? pressedIcon : normalIcon;
		if (icon != want)
			icon = want;
	}
}

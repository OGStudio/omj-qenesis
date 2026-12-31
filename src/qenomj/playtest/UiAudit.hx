package qenomj.playtest;

#if (debug && sys)
import h2d.col.Point;
import qenesis.uielements.containers.ScrollBox;
import qenesis.uielements.core.UIElement;
import qenesis.uielements.widgets.Button;
import qenesis.uielements.widgets.Label;
import qenomj.ui.Lang;

/**
	Looks for layout mistakes in the UI on screen, for the playtests: a text that was cut to fit
	its button or is wider than its box, an element that leaves the window or its panel, a text without a
	translation, and drawings that still use a deleted texture (they come out purple).
	Elements inside a scroll box are only checked for their texts, since scrolled content is
	clipped on purpose, and a dialog that is still swinging in is skipped.
**/
class UiAudit {
	/** Scene pixels an element may stick out, for rounding and borders. **/
	static inline var SLACK:Float = 4;

	/** The mistakes under `root`, each a readable line. `hangs`: the root hangs from the top edge (the HUD bar). **/
	public static function run(root:h2d.Object, width:Float, height:Float, hangs:Bool):Array<String> {
		var problems:Array<String> = [];
		walk(root, null, {width: width, height: height, hangs: hangs}, problems, false);
		var stale = staleDrawings(root);
		if (stale > 0)
			problems.push('$stale drawings use a deleted texture');
		return problems;
	}

	/** Visible tile groups and bitmaps under `obj` that draw from a disposed texture. **/
	static function staleDrawings(obj:h2d.Object):Int {
		if (!obj.visible)
			return 0;
		var count = 0;
		var group = Std.downcast(obj, h2d.TileGroup);
		var bitmap = Std.downcast(obj, h2d.Bitmap);
		if (group != null) {
			var entry = @:privateAccess group.content.state.head;
			while (entry != null) {
				if (entry.count > 0 && entry.texture != null && entry.texture.isDisposed()) {
					count++;
					break;
				}
				entry = entry.next;
			}
		} else if (bitmap != null && bitmap.tile != null && bitmap.tile.getTexture() != null && bitmap.tile.getTexture().isDisposed())
			count++;
		for (child in obj)
			count += staleDrawings(child);
		return count;
	}

	static function walk(obj:h2d.Object, panel:Null<UIElement>, window:{width:Float, height:Float, hangs:Bool}, problems:Array<String>, scrolled:Bool):Void {
		if (!obj.visible || Math.abs(obj.rotation) > 0.0001)
			return;
		var element = Std.downcast(obj, UIElement);
		if (element != null && element.elementWidth > 0 && element.elementHeight > 0) {
			checkText(element, problems);
			if (!scrolled && (element.id != null || Std.isOfType(element, Label) || Std.isOfType(element, Button))) {
				var box = sceneBox(element);
				if (box.x0 < -SLACK || box.x1 > window.width + SLACK || box.y1 > window.height + SLACK || (!window.hangs && box.y0 < -SLACK))
					problems.push('${name(element)} leaves the window (${Std.int(box.x0)}, ${Std.int(box.y0)} to ${Std.int(box.x1)}, ${Std.int(box.y1)})');
				else if (panel != null) {
					var outer = sceneBox(panel);
					if (box.x0 < outer.x0 - SLACK || box.x1 > outer.x1 + SLACK || box.y0 < outer.y0 - SLACK || box.y1 > outer.y1 + SLACK)
						problems.push('${name(element)} leaves its panel ${panel.id}');
				}
			}
			if (element.id != null && StringTools.startsWith(element.id, "dlg") && Std.downcast(element, Button) == null && Std.downcast(element, Label) == null)
				panel = element;
		}
		var inside = scrolled || Std.isOfType(obj, ScrollBox);
		for (child in obj)
			walk(child, panel, window, problems, inside);
	}

	static function checkText(element:UIElement, problems:Array<String>):Void {
		var shown:Null<String> = null;
		var key:Null<String> = null;
		var button = Std.downcast(element, Button);
		var label = Std.downcast(element, Label);
		var drawing:h2d.Text = null;
		if (button != null) {
			drawing = @:privateAccess button.textDisplay;
			key = button.text;
			shown = button.localizedText;
			var drawn = @:privateAccess button.shownText;
			if (drawn != null && drawn != "" && shown != null && drawn != shown)
				problems.push('${name(element)}: the text "$shown" is cut to "$drawn"');
		} else if (label != null) {
			drawing = @:privateAccess label.textDisplay;
			key = label.text;
			shown = label.localizedText;
		}
		if (drawing != null && shown != null && shown != "") {
			var width = drawing.textWidth * drawing.scaleX;
			if (width > element.elementWidth + 1)
				problems.push('${name(element)}: the text "$shown" is wider than its box (${Math.ceil(width)} of ${Std.int(element.elementWidth)})');
		}
		if (key != null && element.localize && Lang.current != "en" && shown == key && ~/[A-Za-z]{2}/.match(key) && !Lang.hasTranslation(key))
			problems.push('${name(element)}: "$key" has no ${Lang.current} translation');
	}

	static function sceneBox(e:UIElement):{x0:Float, y0:Float, x1:Float, y1:Float} {
		var a = e.localToGlobal(new Point(0, 0));
		var b = e.localToGlobal(new Point(e.elementWidth, e.elementHeight));
		return {x0: Math.min(a.x, b.x), y0: Math.min(a.y, b.y), x1: Math.max(a.x, b.x), y1: Math.max(a.y, b.y)};
	}

	static function name(e:UIElement):String {
		if (e.id != null && e.id != "")
			return e.id;
		var label = Std.downcast(e, Label);
		if (label != null)
			return 'label "${label.text}"';
		var parent = e.container;
		return Type.getClassName(Type.getClass(e)).split(".").pop() + (parent != null && parent.id != null ? ' in ${parent.id}' : "");
	}
}
#end

package qenomj;

/** How the scene backdrop behind the board and table is rendered. */
enum SceneBackdrop {
	/** The standard furnished room. */
	MeshRoom;
	/** The seasonal New Year's Eve room. */
	NewYearsEve;
	/** A skybox loaded from the given resource folder. */
	Cubemap(folder:String);
}

typedef ScenePresetEntry = {
	/** Stable preset identifier. */
	id:String,
	/** Numeric identifier stored in settings. */
	saveId:Int,
	/** Display label translation key. */
	label:String,
	/** Backdrop rendered for the preset. */
	backdrop:SceneBackdrop
};

class ScenePreset {
	/** Keep the cubemap available for development, outside player settings. */
	public static final ROOM_CUBEMAP:ScenePresetEntry = {id: "room_lite", saveId: 1, label: "Room Cubemap", backdrop: Cubemap("room_lite")};

	/** Save IDs stay stable when options are removed or reordered. */
	public static final OPTIONS:Array<ScenePresetEntry> = [
		{id: "room", saveId: 0, label: "Room", backdrop: MeshRoom},
		{id: "new_year", saveId: 3, label: "New Year's Eve", backdrop: NewYearsEve}
	];

	/** Finds the saved preset's menu index, defaulting to the first preset. */
	public static function indexForSaveId(id:Int):Int {
		for (i in 0...OPTIONS.length)
			if (OPTIONS[i].saveId == id)
				return i;
		return 0;
	}
}

package qenomj.net;

/**
	A newer release reported by the update server (`UpdateProtocol.parseResponse`): its
	version, the download page (already checked to be a plain http/https URL) and optional
	short release notes (control characters stripped, length capped; null when absent).
**/
typedef UpdateInfo = {
	/** Version of the available release. */
	var version:String;
	/** URL for obtaining the release. */
	var url:String;
	/** Release notes, if supplied. */
	var notes:Null<String>;
}

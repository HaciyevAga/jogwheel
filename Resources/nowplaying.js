// Prints what macOS says is playing, one JSON object per line, twice a second.
// Runs inside /usr/bin/osascript because since macOS 15.4 only Apple-signed programs may read this.
// It takes no input. When Jogwheel quits, the output pipe closes and this stops.
ObjC.import('Foundation');
$.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
const request = $.NSClassFromString('MRNowPlayingRequest');
const output = $.NSFileHandle.fileHandleWithStandardOutput;

function read() {
  const item = request.localNowPlayingItem;
  if (item.isNil()) return {};
  const info = item.nowPlayingInfo;
  const raw = key => info.objectForKey('kMRMediaRemoteNowPlayingInfo' + key);
  const get = key => { const v = raw(key); return v.isNil() ? null : ObjC.unwrap(v); };
  const stamp = raw('Timestamp');
  return {
    app: ObjC.unwrap(request.localNowPlayingPlayerPath.client.bundleIdentifier),
    playing: !!request.localIsPlaying,
    title: get('Title'), artist: get('Artist'), album: get('Album'),
    duration: get('Duration'), elapsed: get('ElapsedTime'),
    age: stamp.isNil() ? 0 : -stamp.timeIntervalSinceNow,
  };
}

while (true) {
  let line;
  try { line = read(); } catch (e) { line = { error: true }; }
  output.writeData($(JSON.stringify(line) + '\n').dataUsingEncoding(4));
  delay(0.5);
}

// テスト対象のコールバックは MainActor 隔離で、Swift 6 ではそこからキャプチャしたローカル var を書き換えられないため、MainActor の箱に貯める
@MainActor
final class Recorder<Value> {
    var values: [Value] = []
}

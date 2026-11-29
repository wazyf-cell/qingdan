/// 内置的「图片识别测试」用图：白底黑字、128×128、内容是数字 1。
///
/// 不是 1×1 空图——那样只能证明「请求没报错」，证明不了视觉通道真的读到了像素。
/// 这张图极小（313 字节），随包内置，用户点「测试图片识别」时发给模型问「图中数字」。
library;

/// `data:image/png;base64,...` 形式的测试图。
const String kVisionTestImageDataUrl =
    'data:image/png;base64,'
    'iVBORw0KGgoAAAANSUhEUgAAAIAAAACACAIAAABMXPacAAABAElEQVR42u3dwQkAMAgEQftvOqnARyBy'
    'ILMVyE0B1lG0MgEAAAIAQAAACEB/6GMAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgDxADQcAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAyANMgwEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAA/g+69eEDAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAsBlAAAAIAAAAAgBAsS4mqWdw6xj4CQAA'
    'AABJRU5ErkJggg==';

/// 测试图对应的标准答案（模型答出数字 1 即视为通过）。
const String kVisionTestExpected = '1';

import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
void main(){
 test('ayah timings parse + verseAt',(){
  final t=AyahTiming.parse({'data':[[0,0,1000],[1,1000,5000],[2,5000,9000]]});
  expect(t.length,3);
  expect(AyahTiming.verseAt(t,500),isNull);
  expect(AyahTiming.verseAt(t,1000),1);
  expect(AyahTiming.verseAt(t,8999),2);
  expect(AyahTiming.verseAt(t,9000),isNull);
 });
}

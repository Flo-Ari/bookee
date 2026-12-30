import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bookee/application/entry_feedback.dart';
import 'package:bookee/infrastructure/entry_audio.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('iOS and Android cues are serialized as mixed media playback',() {
    final context=EntryAudio.mediaContext;
    expect(context.iOS.toJson(),{'category':'playback','options':['mixWithOthers']});
    expect(context.android.toJson(),containsPair('usageType',1)); // USAGE_MEDIA
    expect(context.android.toJson(),containsPair('audioFocus',0)); // No focus request
    expect(context.android.toJson(),containsPair('audioMode',0)); // MODE_NORMAL
    expect(context.android.isSpeakerphoneOn,isFalse);
    expect(context.android.stayAwake,isFalse);
  },skip:kIsWeb);
  testWidgets('slow opening preload still plays after the former 450 ms cutoff',(tester)async{
    final loaded=Completer<EntrySound?>();
    final requested=<EntryCue>[];
    var plays=0;
    final audio=EntryAudio(loader:(cue)async{
      requested.add(cue);
      return cue==EntryCue.open?await loaded.future:null;
    });
    audio.prepare();
    expect(requested,[EntryCue.open]);
    final opening=audio.play(EntryCue.open);
    await tester.pump(const Duration(milliseconds:500));
    loaded.complete(EntrySound(()async{plays++;},()async{}));
    await tester.pump();
    await opening;
    expect(plays,1);
    expect(requested.first,EntryCue.open);
    expect(requested.where((cue)=>cue==EntryCue.open).length,1);
  });

  test('opening retries a broken pool, and plays again on the next opening',()async{
    var loads=0,plays=0,disposals=0;
    final audio=EntryAudio(loader:(cue)async{
      if(cue!=EntryCue.open)return null;
      loads++;
      if(loads==1)return EntrySound(()async{throw StateError('native audio failed');},()async{disposals++;});
      return EntrySound(()async{plays++;},()async{});
    });
    await audio.play(EntryCue.open);
    await audio.play(EntryCue.open);
    expect(loads,2);expect(plays,2);expect(disposals,1);
  });

  test('first open plays before other preloads, and first completion shares its in-flight load',()async{
    final open=Completer<EntrySound?>();
    final saved=Completer<EntrySound?>();
    final events=<String>[];
    final audio=EntryAudio(loader:(cue){
      events.add('load ${cue.name}');
      if(cue==EntryCue.open)return open.future;
      if(cue==EntryCue.complete)return saved.future;
      return Future.value(null);
    });
    audio.prepare();
    final firstTap=audio.play(EntryCue.open);
    expect(events,['load open']);
    open.complete(EntrySound(()async{events.add('play open');},()async{}));
    await firstTap;
    expect(events.take(3),['load open','play open','load category']);
    final firstSave=audio.play(EntryCue.complete);
    saved.complete(EntrySound(()async{events.add('play complete');},()async{}));
    await firstSave;
    expect(events.where((event)=>event=='load complete'),hasLength(1));
    expect(events,contains('play complete'));
  });

  test('opening stops after two failed media attempts',()async{
    var loads=0;
    final audio=EntryAudio(loader:(_)async{loads++;return null;});
    await audio.play(EntryCue.open);
    expect(loads,2);
  });

  testWidgets('stalled initialization retries media and disposes the late pool',(tester)async{
    final loaded=Completer<EntrySound?>();
    var loads=0,plays=0,latePlays=0,disposals=0;
    final audio=EntryAudio(loader:(cue)async{
      if(cue!=EntryCue.open)return null;
      if(++loads==1)return loaded.future;
      return EntrySound(()async{plays++;},()async{});
    },openLoadTimeout:const Duration(milliseconds:30));
    final opening=audio.play(EntryCue.open);
    await tester.pump(const Duration(milliseconds:30));
    await opening;
    expect(loads,2);expect(plays,1);
    loaded.complete(EntrySound(()async{latePlays++;},()async{disposals++;}));
    await tester.pump();
    expect(latePlays,0);expect(disposals,1);
  });
}

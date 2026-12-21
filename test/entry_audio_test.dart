import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:bookee/application/entry_feedback.dart';
import 'package:bookee/infrastructure/entry_audio.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('slow opening preload still plays after the former 450 ms cutoff',()async{
    final loaded=Completer<EntrySound?>();
    final requested=<EntryCue>[];
    var plays=0,fallbacks=0;
    final audio=EntryAudio(loader:(cue)async{
      requested.add(cue);
      return cue==EntryCue.open?await loaded.future:null;
    },fallback:()async{fallbacks++;});
    audio.prepare();
    expect(requested,[EntryCue.open]);
    final opening=audio.play(EntryCue.open);
    await Future<void>.delayed(const Duration(milliseconds:500));
    loaded.complete(EntrySound(()async{plays++;},()async{}));
    await opening;
    expect(plays,1);expect(fallbacks,0);
    expect(requested.first,EntryCue.open);
    expect(requested.where((cue)=>cue==EntryCue.open).length,1);
  });

  test('opening retries a broken pool, and plays again on the next opening',()async{
    var loads=0,plays=0,disposals=0,fallbacks=0;
    final audio=EntryAudio(loader:(cue)async{
      if(cue!=EntryCue.open)return null;
      loads++;
      if(loads==1)return EntrySound(()async{throw StateError('native audio failed');},()async{disposals++;});
      return EntrySound(()async{plays++;},()async{});
    },fallback:()async{fallbacks++;});
    await audio.play(EntryCue.open);
    await audio.play(EntryCue.open);
    expect(loads,2);expect(plays,2);expect(disposals,1);expect(fallbacks,0);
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

  test('opening falls back when loading fails twice',()async{
    var loads=0,fallbacks=0;
    final audio=EntryAudio(loader:(_)async{loads++;return null;},fallback:()async{fallbacks++;});
    await audio.play(EntryCue.open);
    expect(loads,2);expect(fallbacks,1);
  });

  test('stalled initialization triggers the fallback and disposes the late pool',()async{
    final loaded=Completer<EntrySound?>();
    var fallbacks=0,plays=0,disposals=0;
    final audio=EntryAudio(loader:(_)async=>await loaded.future,
      fallback:()async{fallbacks++;},openLoadTimeout:const Duration(milliseconds:30));
    await audio.play(EntryCue.open);
    expect(fallbacks,1);
    loaded.complete(EntrySound(()async{plays++;},()async{disposals++;}));
    await Future<void>.delayed(Duration.zero);
    expect(plays,0);expect(disposals,1);
  });
}

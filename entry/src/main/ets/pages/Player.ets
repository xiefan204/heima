
import { router } from '@kit.ArkUI';
import { PlayerParams, SongItemType } from '../models/MusicModels';
import { getSongList } from '../api/MusicApi';
import { COLOR_ACCENT, COLOR_SUB, COLOR_TEXT, COLOR_WEAK } from '../common/Theme';
import { formatTime } from '../common/Widgets';
import { goBack } from '../common/Nav';
import { MusicPlayer } from '../player/MusicPlayer';

/** 播放模式：列表循环 */
const MODE_LIST: number = 0;
/** 播放模式：单曲循环 */
const MODE_SINGLE: number = 1;
/** 播放模式：随机播放 */
const MODE_RANDOM: number = 2;

@Entry
@Component
struct Player {
  @StorageProp('topSafe') topSafe: number = 0;
  @StorageProp('bottomSafe') bottomSafe: number = 0;
  @State current: SongItemType = new SongItemType(1, '逐梦星辰', '云雀合唱团', $r('app.media.cover_1'), 252);
  /** 播放队列（教材 playlist） */
  @State songs: SongItemType[] = [];
  /** 当前歌曲在队列中的下标（教材 playIndex） */
  @State playIndex: number = 0;
  @State progress: number = 0;
  @State playing: boolean = true;
  @State liked: boolean = false;
  /** 真实播放器是否可用（不可用时走计时模拟降级） */
  @State audioReady: boolean = false;
  /** 播放列表面板是否展开 */
  @State showList: boolean = false;
  /** 当前播放模式：0 列表循环 / 1 单曲循环 / 2 随机 */
  @State playMode: number = MODE_LIST;
  private player: MusicPlayer | null = null;
  private timerId: number = -1;

  aboutToAppear(): void {
    const raw: Object | undefined = router.getParams();
    if (raw !== undefined && raw !== null) {
      const params: PlayerParams = raw as PlayerParams;
      this.current = new SongItemType(params.id, params.title, params.artist, params.cover,
        params.duration > 0 ? params.duration : 240, params.url);
    }

    this.player = new MusicPlayer({
      onPrepared: (durationSec: number) => {
        if (durationSec > 0) {
          this.current.duration = Math.floor(durationSec);
        }
        this.player?.play();
      },
      onPlaying: () => {
        this.playing = true;
      },
      onPaused: () => {
        this.playing = false;
      },
      onProgress: (positionSec: number, durationSec: number) => {
        this.progress = Math.floor(positionSec);
        if (durationSec > 0) {
          this.current.duration = Math.floor(durationSec);
        }
      },
      onCompleted: () => {
        this.handleCompleted();
      },
      onError: (message: string) => {
        this.audioReady = false;
        this.startFallbackTimer();
      }
    });

    getSongList().then((list: SongItemType[]) => {
      this.songs = list;
      this.alignCurrent();
    });

    this.startSong(this.current);
  }

  aboutToDisappear(): void {
    this.stopFallbackTimer();
    if (this.player !== null) {
      this.player.release();
      this.player = null;
    }
  }

  /** 把进入页面的当前歌曲对齐到队列：命中则定位下标，未命中则插到队首 */
  private alignCurrent(): void {
    if (this.songs.length === 0) {
      this.songs = [this.current];
      this.playIndex = 0;
      return;
    }
    const idx: number = this.indexOfId(this.current.id);
    if (idx >= 0) {
      this.playIndex = idx;
    } else {
      this.songs = [this.current].concat(this.songs);
      this.playIndex = 0;
    }
  }

  private indexOfId(id: number): number {
    for (let i = 0; i < this.songs.length; i++) {
      if (this.songs[i].id === id) {
        return i;
      }
    }
    return -1;
  }

  /** 加载指定歌曲：有可用 url 则走真实播放器，否则启动计时模拟 */
  private startSong(song: SongItemType): void {
    this.progress = 0;
    this.playing = true;
    this.audioReady = false;
    this.stopFallbackTimer();

    const url: string = song.url !== undefined ? song.url : '';
    if (url.length === 0 || this.player === null) {
      this.startFallbackTimer();
      return;
    }

    this.player.load(url).then((ok: boolean) => {
      if (ok) {
        this.audioReady = true;
      } else {
        this.audioReady = false;
        this.startFallbackTimer();
      }
    });
  }

  private startFallbackTimer(): void {
    if (this.timerId !== -1) {
      return;
    }
    this.timerId = setInterval(() => {
      this.tick();
    }, 1000);
  }

  private stopFallbackTimer(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private tick(): void {
    if (!this.playing) {
      return;
    }
    if (this.progress >= this.current.duration) {
      this.progress = this.current.duration;
      this.handleCompleted();
      return;
    }
    this.progress = this.progress + 1;
  }

  /** 播放结束：按播放模式自动连播 */
  private handleCompleted(): void {
    this.playing = false;
    this.progress = this.current.duration;

    if (this.songs.length <= 1) {
      this.playSong(this.current);
      return;
    }
    if (this.playMode === MODE_SINGLE) {
      this.playSong(this.current);
    } else if (this.playMode === MODE_RANDOM) {
      this.playIndex = this.randomIndex(this.playIndex);
      this.playSong(this.songs[this.playIndex]);
    } else {
      this.switchSong(1);
    }
  }

  /** 随机取一个与当前不同的下标；队列不足两首时返回当前下标 */
  private randomIndex(exclude: number): number {
    if (this.songs.length <= 1) {
      return exclude;
    }
    let r: number = Math.floor(Math.random() * this.songs.length);
    while (r === exclude) {
      r = Math.floor(Math.random() * this.songs.length);
    }
    return r;
  }

  /** 上一首 / 下一首：offset 为 -1 上一首，1 下一首 */
  private switchSong(offset: number): void {
    if (this.songs.length === 0) {
      return;
    }
    let next: number;
    if (this.playMode === MODE_SINGLE) {
      next = this.playIndex;
    } else if (this.playMode === MODE_RANDOM) {
      next = this.randomIndex(this.playIndex);
    } else {
      next = (this.playIndex + offset + this.songs.length) % this.songs.length;
    }
    this.playIndex = next;
    this.playSong(this.songs[next]);
  }

  /** 点击队列中某首歌曲切歌 */
  private playByIndex(index: number): void {
    if (index < 0 || index >= this.songs.length) {
      return;
    }
    this.playIndex = index;
    this.playSong(this.songs[index]);
  }

  /** 从播放队列移除一首；若移除当前歌曲则自动切到下一首 */
  private removeSong(index: number): void {
    if (index < 0 || index >= this.songs.length) {
      return;
    }
    const list: SongItemType[] = this.songs.slice();
    list.splice(index, 1);

    if (list.length === 0) {
      this.songs = [];
      this.playIndex = 0;
      this.stopFallbackTimer();
      if (this.player !== null) {
        this.player.release();
        this.player = null;
      }
      this.playing = false;
      return;
    }

    if (index === this.playIndex) {
      const next: number = index >= list.length ? 0 : index;
      this.songs = list;
      this.playIndex = next;
      this.playSong(list[next]);
    } else {
      this.songs = list;
      if (index < this.playIndex) {
        this.playIndex = this.playIndex - 1;
      }
    }
  }

  /** 切换播放模式：列表循环 -> 单曲循环 -> 随机播放 */
  private toggleMode(): void {
    this.playMode = (this.playMode + 1) % 3;
  }

  private modeIcon(): Resource {
    if (this.playMode === MODE_SINGLE) {
      return $r('app.media.ic_single_play');
    }
    if (this.playMode === MODE_RANDOM) {
      return $r('app.media.ic_random');
    }
    return $r('app.media.ic_repeat');
  }

  private modeText(): string {
    if (this.playMode === MODE_SINGLE) {
      return '单曲循环';
    }
    if (this.playMode === MODE_RANDOM) {
      return '随机播放';
    }
    return '列表循环';
  }

  private onComment(): void {
    // 评论面板待接入
  }

  @Builder
  TopBar() {
    Row() {
      Stack({ alignContent: Alignment.Center }) {
        Image($r('app.media.ic_back'))
          .width(20)
          .height(20)
          .fillColor(COLOR_TEXT)
      }
      .width(48)
      .height(48)
      .onClick(() => {
        goBack();
      })

      Column() {
        Text('正在播放')
          .fontSize(14)
          .fontColor(COLOR_TEXT)
        Text(this.modeText() + ' · 第 ' + (this.playIndex + 1).toString() + ' / ' + this.songs.length.toString() + ' 首')
          .fontSize(10)
          .fontColor(COLOR_WEAK)
          .margin({ top: 2 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Center)

      Image($r('app.media.ic_share'))
        .width(18)
        .height(18)
        .fillColor(COLOR_TEXT)
    }
    .width('100%')
    .height(44)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  ModeButton() {
    Stack({ alignContent: Alignment.Center }) {
      Image(this.modeIcon())
        .width(20)
        .height(20)
        .fillColor(COLOR_TEXT)
    }
    .width(44)
    .height(44)
    .borderRadius(22)
    .backgroundColor('#1AFFFFFF')
    .onClick(() => {
      this.toggleMode();
    })
  }

  @Builder
  PrevButton() {
    Stack({ alignContent: Alignment.Center }) {
      Image($r('app.media.ic_prev'))
        .width(20)
        .height(20)
        .fillColor(COLOR_TEXT)
    }
    .width(48)
    .height(48)
    .borderRadius(24)
    .backgroundColor('#1AFFFFFF')
    .onClick(() => {
      this.switchSong(-1);
    })
  }

  @Builder
  PlayButton() {
    Stack({ alignContent: Alignment.Center }) {
      Image(this.playing ? $r('app.media.ic_pause') : $r('app.media.ic_play'))
        .width(26)
        .height(26)
        .fillColor('#ffffff')
    }
    .width(68)
    .height(68)
    .borderRadius(34)
    .backgroundColor(COLOR_ACCENT)
    .shadow({ radius: 22, color: '#66E4608B', offsetY: 8 })
    .onClick(() => {
      if (this.audioReady && this.player !== null) {
        if (this.playing) {
          this.player.pause();
        } else {
          this.player.play();
        }
        return;
      }
      if (this.progress >= this.current.duration) {
        this.progress = 0;
      }
      this.playing = !this.playing;
    })
  }

  @Builder
  NextButton() {
    Stack({ alignContent: Alignment.Center }) {
      Image($r('app.media.ic_next'))
        .width(20)
        .height(20)
        .fillColor(COLOR_TEXT)
    }
    .width(48)
    .height(48)
    .borderRadius(24)
    .backgroundColor('#1AFFFFFF')
    .onClick(() => {
      this.switchSong(1);
    })
  }

  @Builder
  QueueRow(item: SongItemType, index: number, isCurrent: boolean) {
    Row() {
      Image(item.cover)
        .width(48)
        .height(48)
        .borderRadius(8)
        .objectFit(ImageFit.Cover)
        .onClick(() => {
          this.playByIndex(index);
        })

      Column() {
        Text(item.title)
          .fontSize(15)
          .fontWeight(isCurrent ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(isCurrent ? COLOR_ACCENT : COLOR_TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(item.artist + ' · ' + formatTime(item.duration))
          .fontSize(11)
          .fontColor(COLOR_WEAK)
          .margin({ top: 3 })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 12 })
      .onClick(() => {
        this.playByIndex(index);
      })

      if (isCurrent) {
        Image($r('app.media.ic_music_play'))
          .width(16)
          .height(16)
          .fillColor(COLOR_ACCENT)
          .margin({ right: 10 })
      }

      Image($r('app.media.ic_close'))
        .width(15)
        .height(15)
        .fillColor(COLOR_WEAK)
        .onClick(() => {
          this.removeSong(index);
        })
    }
    .width('100%')
    .height(64)
    .padding({ left: 14, right: 14 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  PlayListPanel() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 半透明遮罩，点击收起面板
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#99000000')
        .onClick(() => {
          this.showList = false;
        })

      Column() {
        Row() {
          Text('播放列表')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(COLOR_TEXT)
          Text('(' + this.songs.length.toString() + ')')
            .fontSize(12)
            .fontColor(COLOR_SUB)
            .margin({ left: 6 })
          Blank()
          Image($r('app.media.ic_close'))
            .width(18)
            .height(18)
            .fillColor(COLOR_TEXT)
            .onClick(() => {
              this.showList = false;
            })
        }
        .width('100%')
        .height(52)
        .padding({ left: 18, right: 18 })
        .alignItems(VerticalAlign.Center)

        Divider()
          .strokeWidth(0.5)
          .color('#26262e')

        if (this.songs.length === 0) {
          Column() {
            Text('暂无歌曲')
              .fontSize(13)
              .fontColor(COLOR_WEAK)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 4 }) {
            ForEach(this.songs, (item: SongItemType, index: number) => {
              ListItem() {
                this.QueueRow(item, index, index === this.playIndex)
              }
            }, (item: SongItemType, index: number) => `${item.id}_${index}`)
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .padding({ bottom: this.bottomSafe + 12 })
        }
      }
      .width('100%')
      .height('62%')
      .backgroundColor('#17171c')
      .borderRadius({ topLeft: 20, topRight: 20 })
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Image(this.current.cover)
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Cover)
        .blur(60)
        .opacity(0.45)

      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#B3060608')

      Column() {
        this.TopBar()

        Blank()

        Image(this.current.cover)
          .width('62%')
          .aspectRatio(1)
          .constraintSize({ maxWidth: 300, maxHeight: 300 })
          .borderRadius(20)
          .objectFit(ImageFit.Cover)
          .shadow({ radius: 40, color: '#66000000', offsetY: 16 })

        Text(this.current.title)
          .fontSize(23)
          .fontWeight(FontWeight.Bold)
          .fontColor(COLOR_TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 26 })

        Text(this.current.artist)
          .fontSize(13)
          .fontColor(COLOR_SUB)
          .margin({ top: 8 })

        Blank()

        Slider({
          value: this.progress,
          min: 0,
          max: this.current.duration > 0 ? this.current.duration : 1,
          step: 1,
          style: SliderStyle.OutSet
        })
          .width('100%')
          .blockColor(COLOR_ACCENT)
          .selectedColor(COLOR_ACCENT)
          .trackColor('#3a3a42')
          .trackThickness(3)
          .onChange((value: number, mode: SliderChangeMode) => {
            this.progress = value;
            if (this.audioReady) {
              this.player?.seekTo(value);
            }
          })

        Row() {
          Text(formatTime(this.progress))
            .fontSize(11)
            .fontColor(COLOR_SUB)
          Blank()
          Text(formatTime(this.current.duration))
            .fontSize(11)
            .fontColor(COLOR_WEAK)
        }
        .width('100%')
        .padding({ left: 4, right: 4 })

        Row() {
          this.ModeButton()
          this.PrevButton()
          this.PlayButton()
          this.NextButton()
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceEvenly)
        .margin({ top: 26 })

        Row() {
          Column() {
            Image($r('app.media.ic_heart'))
              .width(20)
              .height(20)
              .fillColor(this.liked ? COLOR_ACCENT : COLOR_TEXT)
            Text('喜欢')
              .fontSize(10)
              .fontColor(COLOR_WEAK)
              .margin({ top: 5 })
          }
          .layoutWeight(1)
          .onClick(() => {
            this.liked = !this.liked;
          })

          Column() {
            Image($r('app.media.ic_comment'))
              .width(20)
              .height(20)
              .fillColor(COLOR_TEXT)
            Text('评论')
              .fontSize(10)
              .fontColor(COLOR_WEAK)
              .margin({ top: 5 })
          }
          .layoutWeight(1)
          .onClick(() => {
            this.onComment();
          })

          Column() {
            Image($r('app.media.ic_song_list'))
              .width(20)
              .height(20)
              .fillColor(COLOR_TEXT)
            Text('列表')
              .fontSize(10)
              .fontColor(COLOR_WEAK)
              .margin({ top: 5 })
          }
          .layoutWeight(1)
          .onClick(() => {
            this.showList = true;
          })
        }
        .width('100%')
        .margin({ top: 30, bottom: this.bottomSafe + 18 })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 26, right: 26, top: this.topSafe + 8 })
      .alignItems(HorizontalAlign.Center)

      if (this.showList) {
        this.PlayListPanel()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#0d0d10')
  }
}

// SPDX-License-Identifier: MIT
// Validate QMediaPlayer with a generated video-only file in a private cache.
// No microphone, camera, audio tracks, display connection or GUI surface.
#include <QCoreApplication>
#include <QAbstractVideoSurface>
#include <QVideoFrame>
#include <QUrl>
#include <QMediaPlayer>
#include <QFileInfo>
#include <QFile>
#include <QTimer>
#include <cstdio>
#include <cstdlib>
#include <unistd.h>

class Receiver : public QAbstractVideoSurface {
public:
    int valid=0, bad=0, repeat=0, untagged=0;
    qint64 previous=-1;
    bool hardware=false;
    bool cpu=false;
    bool backend=false;
    QList<QVideoFrame::PixelFormat> supportedPixelFormats(QAbstractVideoBuffer::HandleType h) const override
    {
        if(h!=QAbstractVideoBuffer::NoHandle) return {};
        return {QVideoFrame::Format_NV12, QVideoFrame::Format_YUV420P};
    }
    bool present(const QVideoFrame &f) override
    {
        QVideoFrame view(f);
        if(!view.isValid())return true;
        bool first=(valid+bad)==0;
        if(first) {
            QFile maps("/proc/self/maps");
            if (maps.open(QIODevice::ReadOnly)) {
                auto bytes=maps.readAll();
                backend=bytes.contains("/libgstmediaplayer.so");
                cpu=bytes.contains("/libgstlibav.so");
                hardware=bytes.contains("/libgstvideo4linux2.so");
            }
            printf("qt_backend=%d|v4l2_mapped=%d|libav_mapped=%d|dims=%dx%d|fmt=%d\n",
                   backend,hardware,cpu,view.width(),view.height(),int(view.pixelFormat()));
        }
        if(view.width()!=1920 || view.height()!=1080 ||
           (view.pixelFormat()!=QVideoFrame::Format_NV12 && view.pixelFormat()!=QVideoFrame::Format_YUV420P) ||
           !view.map(QAbstractVideoBuffer::ReadOnly)){++bad;return false;}
        auto p=view.bits();
        int stride=view.bytesPerLine();
        if(!p || stride<1920 || stride>4096 || view.mappedBytes()<stride*1080) {
            ++bad;view.unmap();return false;
        }
        auto luma=[&](int x,int y){
            unsigned v=0;
            for(int i=0;i<10;i++)for(int j=0;j<10;j++)v+=p[(y+i)*stride+x+j];
            return int(v/100);
        };
        int a=luma(15,15),b=luma(55,15),c=luma(15,55),d=luma(55,55),e=luma(1890,1050);
        qint64 t=view.startTime();
        if(t<0)++untagged;
        int n=t>=0 ? int((t*24+500000)/1000000) : valid;
        bool phase=n&1;
        bool ok=(phase?(a>165 && b<75 && c<75 && d>165 && e<75):
                 (a<75 && b>165 && c>165 && d<75 && e>165));
        if(t>=0 && t==previous) ++repeat;
        else if(!ok || n!=valid)++bad;
        else ++valid;
        if(first || !ok || n==47) printf("qt_frame=%d|us=%lld|y=%d,%d,%d,%d,%d|ok=%d\n",n,(long long)t,a,b,c,d,e,ok);
        previous=t;
        view.unmap();
        return true;
    }
};

int main(int argc,char **argv)
{
    if(!getuid() || argc!=2 || QByteArray(argv[1])!="qt" || !qEnvironmentVariableIsSet("MARBLE_HD"))return 2;
    QCoreApplication app(argc,argv);
    setvbuf(stdout,nullptr,_IOLBF,0);
    Receiver receiver;
    QMediaPlayer player;
    bool finished=false, everAudio=false;
    player.setVideoOutput(&receiver);
    QObject::connect(&player,&QMediaPlayer::mediaStatusChanged,&app,[&](QMediaPlayer::MediaStatus status){
        printf("qt_state=%d|duration_ms=%lld\n",int(status),(long long)player.duration());
        if(status==QMediaPlayer::EndOfMedia){finished=true;app.quit();}
        else if(status==QMediaPlayer::InvalidMedia)app.quit();
    });
    QObject::connect(&player,&QMediaPlayer::audioAvailableChanged,&app,[&](bool active) {
        if(active){everAudio=true;player.stop();app.quit();}
    });
    QTimer::singleShot(9200,&app,&QCoreApplication::quit);
    player.setMedia(QUrl::fromLocalFile(QFileInfo("cache/check.mp4").absoluteFilePath()));
    player.play();
    app.exec();
    printf("qt_end=%d|good=%d|bad=%d|repeat=%d|without_time=%d|audio_track=%d|error=%d\n",finished,receiver.valid,receiver.bad,receiver.repeat,receiver.untagged,everAudio,int(player.error()));
    if(player.error()!=QMediaPlayer::NoError)fprintf(stderr,"qt_error=%s\n",qPrintable(player.errorString()));
    player.stop();
    return finished && receiver.backend && receiver.valid==48 && !receiver.bad && !everAudio && player.error()==QMediaPlayer::NoError?0:3;
}

import { Night } from "./Night";
import {
  AbsoluteFill,
  Composition,
  Img,
  registerRoot,
  Sequence,
  staticFile,
  useCurrentFrame,
  useVideoConfig,
} from "remotion";
import story from "./story.json";

const gold = "#ffe696";
const ease = (n: number, length = 18) => {
  const x = Math.max(0, Math.min(1, n / length));
  return x * x * (3 - 2 * x);
};

function Keys({ keys }: { keys: [string, number][] }) {
  const f = useCurrentFrame();
  return (
    <div
      style={{ display: "flex", gap: 20, justifyContent: "center", height: 94 }}
    >
      {keys.map(([key, start]) => {
        const pressed = ease(f - start, 3) - ease(f - start - 6, 6);
        return (
          <div
            key={key}
            style={{
              width: 94,
              lineHeight: "90px",
              fontSize: 48,
              fontWeight: 600,
              opacity: ease(f - start + 6, 7),
              transform: "translateY(" + pressed * 8 + "px)",
              borderRadius: 22,
              color: "#163d39",
              background: pressed > 0.4 ? gold : "#faf8e9",
              boxShadow: "0 7px #acbdb0",
            }}
          >
            {key}
          </div>
        );
      })}
    </div>
  );
}

function Scene({
  kind,
  title,
  frames,
}: {
  kind: string;
  title: string;
  frames: number;
}) {
  const f = useCurrentFrame(),
    vertical = useVideoConfig().height > 1080;
  const mixed = kind === "mixed",
    learn = kind === "learn",
    practice = kind === "practice",
    end = kind === "end",
    intro = kind === "intro";
  const label = (
    {
      intro: "五笔输入",
      mixed: "混合输入",
      learn: "学习区已开启",
      practice: "字根练习",
      privacy: "默认离线",
      end: "LAMPYRIS",
    } as Record<string, string>
  )[kind];
  const appear = ease(f, 17),
    exit = end ? 0 : ease(f - frames + 12, 12);
  const enter = (delay: number) => ({
    opacity: ease(f - delay, 18),
    transform: `translateY(${(1 - ease(f - delay, 18)) * 24}px)`,
  });
  const stage = f < 24 ? "start" : f < 43 ? "n" : f < 165 ? "ni" : "done";
  const heading = (
    <div
      style={{
        fontSize: vertical ? 76 : practice || learn ? 76 : mixed ? 80 : 102,
        letterSpacing: 2,
        lineHeight: 1.32,
        fontWeight: 600,
        textShadow: "0 3px 24px #05142d66",
        ...enter(4),
      }}
    >
      {vertical
        ? title
            .replace("，", "，\n")
            .split("\n")
            .map((line) => <div key={line}>{line}</div>)
        : title}
    </div>
  );
  const caption = (
    <div
      style={{ color: gold, fontSize: 30, fontWeight: 500, letterSpacing: 7 }}
    >
      {label}
    </div>
  );
  return (
    <AbsoluteFill
      style={{
        textAlign: "center",
        alignItems: "center",
        justifyContent: "center",
        opacity: appear * (1 - exit),
        transform: `translateY(${-exit * 14}px)`,
      }}
    >
      {mixed ? (
        <div
          style={{
            display: "grid",
            gap: vertical ? 56 : 22,
            justifyItems: "center",
          }}
        >
          {caption}
          {heading}
          <div
            style={{
              width: vertical ? 954 : 1530,
              height: vertical ? 580 : 552,
              position: "relative",
              textAlign: "left",
            }}
          >
            <div
              style={{
                background: "#1f1f1f",
                borderRadius: 23,
                boxShadow: "0 15px 46px #00162066",
                overflow: "hidden",
                height: 120,
              }}
            >
              <Img
                src={staticFile("text-" + stage + ".png")}
                style={{ height: 120, display: "block" }}
              />
            </div>
            {(stage === "ni" || stage === "n") && (
              <Img
                src={staticFile("input-" + stage + ".png")}
                style={{
                  position: "absolute",
                  top: 125,
                  left: vertical ? 0 : 286,
                  width: vertical ? 954 : stage === "n" ? 1140 : 1174,
                  boxShadow: "0 22px 45px #00162480",
                  borderRadius: 17,
                }}
              />
            )}
            {stage === "ni" && (
              <div
                style={{
                  position: "absolute",
                  top: vertical ? 385 : 400,
                  width: "100%",
                  textAlign: "center",
                  fontSize: 48,
                  color: gold,
                  ...enter(76),
                }}
              >
                按 6 选「你」
              </div>
            )}
            {stage === "done" && (
              <div
                style={{
                  ...enter(170),
                  textAlign: "center",
                  marginTop: 124,
                  fontSize: 66,
                  color: gold,
                }}
              >
                不用切换输入法。
              </div>
            )}
          </div>
          <Keys
            keys={[
              ["N", 24],
              ["I", 43],
              ["6", 165],
            ]}
          />
        </div>
      ) : practice || learn ? (
        <div style={{ display: "flex", alignItems: "center", gap: 60 }}>
          <div
            style={{ textAlign: "left", width: 515, display: "grid", gap: 34 }}
          >
            {caption}
            <div
              style={{
                fontSize: 72,
                lineHeight: 1.45,
                fontWeight: 600,
                ...enter(5),
              }}
            >
              {title.split("，").map((part) => (
                <div key={part}>{part}</div>
              ))}
            </div>
            <div style={{ fontSize: 38, lineHeight: 1.7, ...enter(34) }}>
              {practice ? "「禾」在哪个键上？" : "「悄」的完整码"}
              <br />
              <span
                style={{
                  fontSize: 54,
                  letterSpacing: 10,
                  color: gold,
                  opacity: ease(f - (practice ? 110 : 58)),
                }}
              >
                {practice ? "T" : "NIEG"}
              </span>
            </div>
          </div>
          <div style={{ ...enter(8), width: 1080 }}>
            <Img
              src={staticFile(
                practice
                  ? f < 110
                    ? "question.png"
                    : "feedback.png"
                  : "learning.png",
              )}
              style={{
                display: "block",
                width: "100%",
                borderRadius: 18,
                boxShadow: "0 32px 65px #00162688",
                transform: `scale(${1 + 0.035 * ease(f - 24, 148)})`,
              }}
            />
          </div>
        </div>
      ) : (
        <div
          style={{
            display: "grid",
            justifyItems: "center",
            gap: vertical ? 66 : 32,
            marginBottom: 65,
          }}
        >
          {end && (
            <Img
              src={staticFile("lampyris-icon.png")}
              style={{
                width: 210,
                borderRadius: "24%",
                boxShadow: "0 12px 50px #00162177,0 0 82px #baffbc30",
                transform: `scale(${0.89 + 0.11 * ease(f, 27)})`,
              }}
            />
          )}
          {caption}
          {heading}
          {intro ? (
            <div style={{ fontSize: 58, color: gold, ...enter(28) }}>
              今晚，想见
              <span style={{ opacity: 0.55 + 0.45 * Math.cos(f * 0.2) }}>
                │
              </span>
            </div>
          ) : (
            <div style={{ fontSize: vertical ? 43 : 48, ...enter(23) }}>
              {end
                ? "五笔优先，拼音兜底。"
                : "本地输入　·　零遥测　·　无广告　·　开源可审计"}
            </div>
          )}
          {end && (
            <div style={{ color: gold, fontSize: 40, ...enter(44) }}>
              下载 macOS 版　 input.jokerhub.cn
            </div>
          )}
        </div>
      )}
    </AbsoluteFill>
  );
}

function Film({ name }: { name: keyof typeof story }) {
  let from = 0;
  return (
    <AbsoluteFill
      style={{
        background: "#0c3036",
        color: "#fffcef",
        fontFamily: '"PingFang SC","Noto Sans CJK SC",sans-serif',
      }}
    >
      <Night />
      {story[name].map(([seconds, kind, title]) => {
        const frames = Number(seconds) * 30;
        from += frames;
        return (
          <Sequence key={kind} from={from - frames} durationInFrames={frames}>
            <Scene kind={String(kind)} title={String(title)} frames={frames} />
          </Sequence>
        );
      })}
    </AbsoluteFill>
  );
}

function LiveFrame() {
  return (
    <AbsoluteFill
      style={{ fontFamily: '"PingFang SC",sans-serif', color: "#fffcef" }}
    >
      <Sequence from={-120}>
        <Night />
      </Sequence>
      <div
        style={{
          position: "absolute",
          top: 30,
          left: 192,
          right: 192,
          display: "flex",
          justifyContent: "space-between",
          fontSize: 36,
          fontWeight: 550,
        }}
      >
        <span>五笔优先，拼音兜底。</span>
        <span style={{ color: gold }}>文本编辑 · 实机录屏</span>
      </div>
      <div
        style={{
          position: "absolute",
          left: 192,
          top: 108,
          width: 1536,
          height: 864,
          boxShadow: "0 15px 50px #00132288",
          borderRadius: 18,
        }}
      />
      <div
        style={{
          position: "absolute",
          bottom: 30,
          width: "100%",
          textAlign: "center",
          fontSize: 35,
          textShadow: "0 2px 10px #051420",
        }}
      >
        学习区已开启　·　输入 ni，按 6 选「你」
      </div>
    </AbsoluteFill>
  );
}

const Root = () => (
  <>
    <Composition
      id="LiveFrame"
      component={LiveFrame}
      fps={30}
      width={1920}
      height={1080}
      durationInFrames={270}
    />
    {(Object.keys(story) as (keyof typeof story)[]).map((name) => (
      <Composition
        key={name}
        id={name}
        component={Film}
        defaultProps={{ name }}
        fps={30}
        width={name === "Short" ? 1080 : 1920}
        height={name === "Short" ? 1920 : 1080}
        durationInFrames={story[name].reduce(
          (n, row) => n + Number(row[0]) * 30,
          0,
        )}
      />
    ))}
  </>
);
registerRoot(Root);

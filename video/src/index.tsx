import React from "react";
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

function Panel({ kind }: { kind: string }) {
  const f = useCurrentFrame();
  const vertical = useVideoConfig().height > 1080;
  const learn = kind === "learn",
    practice = kind === "practice";
  const width = vertical ? 940 : 1360;
  const scale = practice ? 0.65 : learn ? 1.55 : vertical ? 1.65 : 1.2;
  const enter = practice || learn ? 0 : 45;
  const pick = ease(f - 90, 30);
  const shift = vertical ? pick * 780 : 0;
  const leave = kind === "mixed" ? ease(f - 175, 12) : 0;
  return (
    <div
      style={{
        width,
        height: practice ? 650 : vertical ? 620 : 460,
        position: "relative",
        margin: "auto",
        opacity: ease(f - enter) * (1 - leave),
        transform: "translateY(" + (1 - ease(f - enter)) * 26 + "px)",
      }}
    >
      <div
        style={{
          position: "absolute",
          top: "50%",
          left: "50%",
          overflow: "hidden",
          borderRadius: 24,
          width: practice ? 936 : learn ? 940 : vertical ? 940 : 1342,
          height: practice ? 644 : learn ? 240 : 364 * scale,
          boxShadow: "0 28px 75px #001b2580",
          transform: "translate(-50%,-50%)",
        }}
      >
        <div
          style={{
            position: "relative",
            transformOrigin: "0 0",
            transform:
              "translate(" +
              -shift +
              "px," +
              (learn ? -239 : 0) +
              "px) scale(" +
              scale +
              ")",
          }}
        >
          <Img
            src={staticFile(practice ? "practice.png" : "candidate.png")}
            style={{ display: "block", width: practice ? 1440 : 1118 }}
          />
          {!practice && (
            <div
              style={{
                position: "absolute",
                border: "4px solid " + gold,
                borderRadius: 14,
                top: learn ? 170 : 66,
                left: learn ? 20 : 22 + 783 * pick,
                width: learn ? 562 : 124 + 18 * pick,
                height: learn ? 136 : 62,
                opacity:
                  ease(f - enter - 15) *
                  (learn ? 1 : 1 - 4 * pick * (1 - pick)),
              }}
            />
          )}
        </div>
      </div>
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
  const f = useCurrentFrame();
  const vertical = useVideoConfig().height > 1080;
  const show = ease(f, 16);
  const mixed = kind === "mixed",
    end = kind === "end",
    intro = kind === "intro";
  const simple = intro || end || kind === "privacy";
  return (
    <AbsoluteFill
      style={{
        alignItems: "center",
        justifyContent: "center",
        textAlign: "center",
        opacity: show * ease(frames - f, 12),
        transform: "translateY(" + (1 - show) * 30 + "px)",
      }}
    >
      <div
        style={{
          display: "flex",
          flexDirection: "column",
          alignItems: "center",
          gap: vertical ? 88 : simple ? 44 : 24,
        }}
      >
        {end && (
          <Img src={staticFile("lampyris-icon.png")} style={{ width: 208 }} />
        )}
        <div
          style={{
            color: gold,
            fontSize: 32,
            letterSpacing: 6,
            fontWeight: 600,
          }}
        >
          {
            {
              intro: "五笔输入",
              mixed: "混合输入",
              learn: "候选窗  /  学习区",
              practice: "五笔练习",
              privacy: "默认离线",
              end: "LAMPYRIS",
            }[kind]
          }
        </div>
        <div
          style={{
            fontSize: vertical ? 76 : simple ? 104 : 82,
            fontWeight: 650,
            letterSpacing: 2,
          }}
        >
          {vertical
            ? title
                .replace("，", "，\n")
                .split("\n")
                .map((t) => <div key={t}>{t}</div>)
            : title}
          {intro && (
            <span style={{ opacity: f % 30 < 19 ? 1 : 0, color: gold }}>│</span>
          )}
        </div>
        {mixed && (
          <div style={{ position: "relative" }}>
            <Panel kind={kind} />
            <AbsoluteFill
              style={{
                justifyContent: "center",
                fontSize: 158,
                color: gold,
                opacity: ease(f - 187),
              }}
            >
              <div>
                你
                <span style={{ fontWeight: 200, opacity: f % 32 < 20 ? 1 : 0 }}>
                  │
                </span>
              </div>
              <div style={{ fontSize: 48, color: "white" }}>无需切换输入法</div>
            </AbsoluteFill>
          </div>
        )}
        {mixed && (
          <Keys
            keys={[
              ["N", 24],
              ["I", 41],
              ["6", 168],
            ]}
          />
        )}
        {!simple && !mixed && <Panel kind={kind} />}
        {kind === "learn" && (
          <div style={{ fontSize: 44, opacity: ease(f - 48) }}>
            悄　·　N　I　E　G
          </div>
        )}
        {kind === "practice" && (
          <div style={{ fontSize: 40, opacity: ease(f - 42) }}>
            「禾」在哪个键上？
            <span style={{ color: gold, opacity: ease(f - 135) }}>　T</span>
          </div>
        )}
        {simple && !intro && (
          <div style={{ fontSize: vertical ? 40 : 48, opacity: ease(f - 28) }}>
            {end
              ? "五笔优先，拼音兜底。"
              : "本地输入　·　零遥测　·　无广告　·　开源可审计"}
          </div>
        )}
        {end && (
          <div style={{ color: gold, fontSize: 38, opacity: ease(f - 58) }}>
            下载 macOS 版　 input.jokerhub.cn
          </div>
        )}
      </div>
    </AbsoluteFill>
  );
}

function Film({ name }: { name: keyof typeof story }) {
  const f = useCurrentFrame();
  let from = 0;
  return (
    <AbsoluteFill
      style={{
        background: "#0c3036",
        color: "#fffcef",
        fontFamily: '"PingFang SC","Noto Sans CJK SC",sans-serif',
      }}
    >
      <Img
        src={staticFile("dusk.svg")}
        style={{
          width: "100%",
          height: "100%",
          objectFit: "cover",
          opacity: 0.44,
        }}
      />
      <AbsoluteFill
        style={{
          background: "linear-gradient(#031f2999,#072e3588 68%,#06243122)",
        }}
      >
        {Array.from({ length: 16 }, (_, i) => (
          <div
            key={i}
            style={{
              position: "absolute",
              left: ((i * 37) % 100) + "%",
              top: 8 + ((i * 29) % 87) + Math.sin(f / 65 + i) * 3 + "%",
              width: 7,
              height: 7,
              borderRadius: 8,
              background: gold,
              opacity: 0.48 + 0.4 * Math.sin(i + f / 21),
              boxShadow: "0 0 18px 6px #ffda67",
            }}
          />
        ))}
      </AbsoluteFill>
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

const Root = () => (
  <>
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

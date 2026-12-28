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
import example from "./example.json";
import guide from "./guide.json";
import story from "./story.json";

// Dark theme from site/index.html, with a lighter secondary ink for the lake.
const ink = "#eef7f2";
const mint = "#8ce4c3";
const muted = "#c4dbd4";
const sans = '-apple-system, "PingFang SC", "Noto Sans CJK SC", sans-serif';
const song = '"Songti SC", "STSong", "Noto Serif CJK SC", ' + sans;
const mono = '"SF Mono", Menlo, monospace';
const typography = {
  fontFamily: sans,
  color: ink,
  fontWeight: 400,
  textShadow: "0 2px 8px #03182199, 0 0 28px #03182177",
};
const keyText = { fontFamily: mono, color: mint, fontWeight: 500 };
const slogan = String(
  story.Promo.find(([, kind]) => kind === "mixed")?.[2] ?? "",
);

function Slogan({
  text = slogan,
  stack = false,
}: {
  text?: string;
  stack?: boolean;
}) {
  const split = text.indexOf("，") + 1;
  if (!split) return <>{text}</>;
  return (
    <>
      {text.slice(0, split)}
      {stack && <br />}
      <span style={{ color: mint }}>{text.slice(split)}</span>
    </>
  );
}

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
              fontSize: 44,
              fontFamily: mono,
              fontWeight: 500,
              textShadow: "none",
              opacity: ease(f - start + 6, 7),
              transform: "translateY(" + pressed * 8 + "px)",
              borderRadius: 22,
              color: pressed > 0.4 ? "#10231d" : ink,
              background: pressed > 0.4 ? mint : "#112f35ed",
              border: "2px solid #8ce4c380",
              boxShadow: "0 5px #082128, inset 0 1px #eef7f22b",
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
  detail,
  frames,
}: {
  kind: string;
  title: string;
  detail?: string;
  frames: number;
}) {
  const f = useCurrentFrame(),
    vertical = useVideoConfig().height > 1080;
  const mixed = kind === "mixed",
    learn = kind === "learn",
    practice = kind === "practice",
    end = kind === "end" || kind === "signature",
    intro = kind === "intro";
  const label = (
    {
      brand: "萤火虫输入法",
      study: "学 · 练 · 用",
      local: "隐私保护",
      signature: "LAMPYRIS",
      intro: "萤火虫输入法",
      mixed: "忘了「你」的五笔编码？",
      learn: "学习区已开启",
      practice: "字根练习",
      privacy: "默认离线",
      end: "LAMPYRIS",
    } as Record<string, string>
  )[kind];
  const entrance = kind === "brand" ? f + 42 : f;
  const appear = ease(entrance, 17),
    exit = end ? 0 : ease(f - frames + 12, 12);
  const enter = (delay: number) => ({
    opacity: ease(entrance - delay, 18),
    transform: `translateY(${(1 - ease(entrance - delay, 18)) * 24}px)`,
  });
  const stage =
    f < 24
      ? "start"
      : f < 43
        ? "n"
        : f < 165
          ? "ni"
          : f < 191
            ? "done"
            : "sentence";
  const narrative = (!end && !!detail) || intro || kind === "privacy";
  const heading = (
    <div
      style={{
        fontFamily: narrative ? song : sans,
        fontSize: end ? (vertical ? 86 : 96) : narrative ? 100 : 76,
        fontWeight: narrative ? 400 : 500,
        letterSpacing: narrative ? 3 : end ? 5 : 1,
        lineHeight: 1.36,
        ...enter(4),
      }}
    >
      {mixed ? <Slogan text={title} stack={vertical} /> : title}
    </div>
  );
  const caption = (
    <div
      style={{
        color: end ? mint : muted,
        fontSize: end ? 28 : 31,
        fontWeight: 400,
        letterSpacing: end ? 8 : 3,
      }}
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
                  left: vertical ? 0 : 134,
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
                  fontSize: 44,
                  color: ink,
                  ...enter(76),
                }}
              >
                按 <span style={keyText}>6</span> 选「你」
              </div>
            )}
            {(stage === "done" || stage === "sentence") && (
              <div
                style={{
                  ...enter(192),
                  textAlign: "center",
                  marginTop: 124,
                  fontSize: 58,
                  color: ink,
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
              [".", 191],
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
                fontSize: 68,
                lineHeight: 1.45,
                fontWeight: 500,
                ...enter(5),
              }}
            >
              {title.split("，").map((part) => (
                <div key={part}>{part}</div>
              ))}
            </div>
            <div
              style={{
                color: muted,
                fontSize: 38,
                lineHeight: 1.7,
                ...enter(34),
              }}
            >
              {practice ? "「禾」在哪个键上？" : "「悄」的完整码"}
              <br />
              <span
                style={{
                  fontSize: 54,
                  letterSpacing: 6,
                  ...keyText,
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
            <div style={{ fontSize: 54, color: muted, ...enter(28) }}>
              {example.prefix}
              <span
                style={{
                  color: "#edc16b",
                  opacity: 0.55 + 0.45 * Math.cos(f * 0.2),
                }}
              >
                │
              </span>
            </div>
          ) : (
            <div
              style={{
                fontSize: end ? 46 : 42,
                color: end ? ink : muted,
                letterSpacing: 1,
                ...enter(23),
              }}
            >
              {detail ?? (end ? <Slogan /> : "无需账号　·　无广告　·　零遥测")}
            </div>
          )}
          {kind === "end" && (
            <div style={{ color: muted, fontSize: 36, ...enter(44) }}>
              下载 macOS 版　
              <span style={{ color: ink, fontWeight: 500 }}>
                input.jokerhub.cn
              </span>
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
        ...typography,
      }}
    >
      <Night />
      {story[name].map(([seconds, kind, title, detail]) => {
        const frames = Number(seconds) * 30;
        from += frames;
        return (
          <Sequence key={kind} from={from - frames} durationInFrames={frames}>
            <Scene kind={String(kind)} title={String(title)} detail={detail ? String(detail) : undefined} frames={frames} />
          </Sequence>
        );
      })}
    </AbsoluteFill>
  );
}

function LiveFrame() {
  return (
    <AbsoluteFill style={typography}>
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
          fontWeight: 500,
        }}
      >
        <span>
          <Slogan />
        </span>
        <span style={{ color: muted, fontWeight: 400, fontSize: 32 }}>
          文本编辑 · 实机录屏
        </span>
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
        <span style={{ color: muted }}>学习区已开启　·　</span>输入{" "}
        <span style={keyText}>ni</span>，按 <span style={keyText}>6</span>{" "}
        选「你」
      </div>
    </AbsoluteFill>
  );
}

function Shortcut({ shortcut }: { shortcut: string }) {
  const shift = shortcut === "⇧ Shift";
  const cap = {
    position: "relative" as const, height: 74, boxSizing: "border-box" as const,
    color: "#f8fafb", background: "linear-gradient(160deg,#42474b,#25292d 68%)",
    border: "2px solid #687177", borderRadius: 13, textShadow: "0 1px 2px #000",
    boxShadow: "inset 0 1px 1px #ffffff28, 0 4px 0 #11171b, 0 5px 0 #718187, 0 8px 12px #0007",
    fontFamily: sans, fontWeight: 500, lineHeight: 1,
  };
  return (
    <div style={{ display: "flex", alignItems: "center", gap: 16 }}>
      <div style={{ ...cap, width: shift ? 174 : 112 }}>
        <span style={{ position: "absolute", top: 5, right: 10, fontSize: 30 }}>{shift ? "⇧" : "⌥"}</span>
        <span style={{ position: "absolute", bottom: 7, left: 10, fontSize: 24 }}>{shift ? "shift" : "option"}</span>
      </div>
      {!shift && <>
        <span style={{ color: muted, fontSize: 32 }}>+</span>
        <div style={{ ...cap, width: 76, display: "grid", placeItems: "center", fontSize: 38 }}>
          {shortcut.split(" ")[1]}
        </div>
      </>}
    </div>
  );
}

function GuideFrame({ times }: { times: number[]; frames: number }) {
  const frame = useCurrentFrame();
  const index = Math.max(0, times.filter((t) => t * 30 <= frame).length - 1);
  const [title, shortcut, hint] = guide[index].map(String);
  return (
    <AbsoluteFill style={{ ...typography, background: "#0c3036" }}>
      <Night />
      <div style={{
        position: "absolute", top: 0, height: 108, left: 192, right: 192,
        display: "flex", alignItems: "center", justifyContent: "space-between",
        fontFamily: '"PingFang SC", sans-serif', letterSpacing: 1,
      }}>
        <div style={{ display: "flex", alignItems: "baseline", gap: 24 }}>
          <span style={{ fontFamily: song, fontSize: 39, letterSpacing: 2 }}>萤火虫输入法</span>
          <span style={{ color: muted, fontSize: 26, letterSpacing: 4 }}>上手指南</span>
        </div>
        <div style={{ display: "flex", alignItems: "center", gap: 24 }}>
          <span style={{ fontFamily: mono, fontSize: 24, color: mint }}>
            0{index + 1} / 0{guide.length}
          </span>
          <span style={{ fontSize: 38, fontWeight: 500 }}>{title}</span>
        </div>
      </div>
      <div style={{
        position: "absolute", bottom: 0, height: 108, width: "100%",
        display: "flex", alignItems: "center", justifyContent: "center", gap: 32,
        background: "linear-gradient(transparent, #03182299)",
        textShadow: "0 2px 6px #031822",
      }}>
        <Shortcut shortcut={shortcut} />
        <span style={{ width: 1, height: 34, background: "#c4dbd466" }} />
        <span style={{ fontFamily: '"PingFang SC", sans-serif', fontSize: 34,
          letterSpacing: 1, lineHeight: 1.45, color: "#f1f7f4" }}>{hint}</span>
      </div>
    </AbsoluteFill>
  );
}

const Root = () => (
  <>
    <Composition
      id="GuideFrame"
      component={GuideFrame}
      defaultProps={{ times: [0], frames: 150 }}
      calculateMetadata={({ props }) => ({ durationInFrames: props.frames })}
      width={1920}
      height={1080}
      fps={30}
      durationInFrames={150}
    />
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

import { useLayoutEffect } from "react";
import {
  useDelayRender,
  getRemotionEnvironment,
  AbsoluteFill,
  random,
  useCurrentFrame,
  useVideoConfig,
} from "remotion";

const times = <T,>(n: number, fn: (i: number) => T) =>
  Array.from({ length: n }, (_, i) => fn(i));
const r = (i: number) => random("lamp-" + i);
const tau = Math.PI * 2;

// A fixed landscape, with independent foreground, water and insect motion.
function ridge(layer: number) {
  const y = (x: number) =>
    Math.round(
      770 +
        layer * 30 -
        ((180 - layer * 19) * Math.abs(x - 980)) / 970 +
        29 * Math.sin(x / 145 + layer) +
        22 * Math.cos(x / 85 + layer * 4) +
        7 * Math.cos(x / 25) +
        r(x + layer) * 6,
    );
  const slope = times(541, (i) => [4 * i - 120, y(4 * i - 120)].join(" ")).join(
    " L",
  );
  const trees = times(430, (i) => {
    const x = i * 5 - 100,
      base = y(x) + 8,
      h = Math.round(((9 + r(i * 8 + layer) * 38) * (layer + 1)) / 3);
    return (
      "M" +
      x +
      " " +
      (base - h) +
      "l-" +
      Math.round(h * 0.22) +
      " " +
      h +
      "h" +
      Math.round(h * 0.44) +
      "Z"
    );
  }).join("");
  return "M-120 910 L" + slope + "V910Z" + trees;
}
const ridges = [0, 1, 2].map(ridge);
const stars = times(155, (i) => (
  <circle
    key={i}
    cx={1920 * r(2 * i)}
    cy={630 * r(2 * i + 1)}
    r={0.4 + 1.3 * r(i + 27)}
    fill="#fff6d5"
    opacity={0.18 + 0.5 * r(i + 65)}
  />
));
const grasses = times(200, (i) => {
  const side = i % 2 ? 1 : -1;
  const x = 960 + side * (430 + r(i) * 610),
    height = (x - 960) ** 2 * 0.00046 * (0.3 + r(i + 42));
  const wind = side * (40 + 80 * r(i + 300));
  return (
    <path
      key={i}
      d={`M${x} 1110 q${-wind * 0.15} ${-height * 0.6} ${-wind} ${-height} Q${x + wind * 0.13} ${1110 - height * 0.6} ${x + 10} 1110`}
      fill={i % 3 ? "#051e28" : "#0b3437"}
    />
  );
});
export function Night() {
  const f = useCurrentFrame(),
    t = f / 30,
    vertical = useVideoConfig().height > 1080;
  // Let Chrome finish painting the full landscape before capturing each frame.
  const { delayRender, continueRender } = useDelayRender();
  useLayoutEffect(() => {
    if (!getRemotionEnvironment().isRendering) return;
    const handle = delayRender("Night scene paint");
    const timer = setTimeout(() => continueRender(handle), 180);
    return () => {
      clearTimeout(timer);
      continueRender(handle);
    };
  }, [f, delayRender, continueRender]);
  const moon = vertical ? 1080 : 1510;
  return (
    <AbsoluteFill style={{ background: "#071e2d" }}>
      <svg
        viewBox="0 0 1920 1080"
        preserveAspectRatio="xMidYMid slice"
        width="100%"
        height="100%"
      >
        <defs>
          <linearGradient id="sky" x2="0" y2="1">
            <stop stopColor="#041829" />
            <stop offset=".42" stopColor="#113851" />
            <stop offset=".62" stopColor="#337574" />
            <stop offset=".78" stopColor="#ffcf84" />
          </linearGradient>
          <linearGradient id="lake" x2="0" y2="1">
            <stop stopColor="#34736f" />
            <stop offset=".25" stopColor="#144951" />
            <stop offset="1" stopColor="#051c2a" />
          </linearGradient>
          <radialGradient id="halo">
            <stop stopColor="#ffefb0" stopOpacity=".7" />
            <stop offset=".18" stopColor="#ffe3ac" stopOpacity=".17" />
            <stop offset="1" stopColor="#7de6d6" stopOpacity="0" />
          </radialGradient>
          <radialGradient id="shade">
            <stop stopColor="#031426" stopOpacity=".74" />
            <stop offset="1" stopColor="#031426" stopOpacity="0" />
          </radialGradient>
        </defs>
        <rect width="1920" height="1080" fill="url(#sky)" />
        {stars}
        <circle cx={moon} cy="145" r="320" fill="url(#halo)" />
        <circle cx={moon} cy="145" r="40" fill="#fff4cd" />
        {ridges.map((d, i) => (
          <path
            key={i}
            d={d}
            transform={`translate(${(i + 1) * 11 * Math.sin(t / 15)} 0)`}
            fill={["#397272", "#225763", "#103541"][i]}
          />
        ))}
        <rect y="811" width="1920" height="269" fill="url(#lake)" />
        {times(142, (i) => {
          const y = r(i + 410),
            x =
              moon +
              (r(i + 16) - 0.5) * (80 + 440 * y) +
              Math.sin(t * 1.4 + i) * 9;
          return (
            <ellipse
              key={i}
              cy={812 + y * 240}
              cx={x}
              rx={3 + r(i) * 39}
              ry={0.6 + y}
              opacity={(1 - y) * (0.2 + 0.15 * Math.sin(t + i))}
              fill="#ffebac"
            />
          );
        })}
        <ellipse cx="960" cy="521" rx="950" ry="548" fill="url(#shade)" />
        <g transform={`translate(${5 * Math.sin(t * 0.65)} 0)`}>{grasses}</g>
      </svg>
      {times(45, (i) => {
        const u = r(i + 72),
          size = 2 + 7 * u * u,
          pulse = 0.5 + 0.5 * Math.sin(t * (0.65 + u) + r(i) * tau);
        const left = 100 * r(i * 7) + 3 * Math.sin(0.42 * t + i),
          top = 10 + r(i * 7 + 1) * 89 + 4 * Math.sin(0.3 * t + i * 8);
        return (
          <div
            key={i}
            style={{
              position: "absolute",
              left: left + "%",
              top: top + "%",
              width: size,
              height: size,
              borderRadius: "50%",
              opacity:
                (0.14 + 0.84 * pulse) *
                (left > 20 && left < 80 && top < 75 ? 0.26 : 1),
              background: "#fff9b8",
              boxShadow:
                "0 0 8px 2px #ffe275,0 0 27px 10px #ffd04880,0 0 70px 25px #deff7840",
              filter: i % 6 === 0 ? "blur(5px)" : undefined,
            }}
          />
        );
      })}
    </AbsoluteFill>
  );
}

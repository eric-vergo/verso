// Released under Apache 2.0 license as described in the file LICENSE.
// Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)

async mode => {
    if (mode === "print") {
        const blocks = document.querySelectorAll("main section > code.hl.lean.block");
        if (!blocks.length) throw Error("Missing elaborated Lean examples");
        return Array.from(blocks, (block, index) => {
            const width = block.scrollWidth - block.clientWidth;
            const height = block.scrollHeight - block.clientHeight;
            if (!block.clientWidth || width > 0 || height > 0) {
                throw Error(`Example ${index} has excess width ${width} and height ${height}`);
            }
            if (getComputedStyle(block).whiteSpace !== "pre-wrap") {
                throw Error(`Example ${index} does not wrap`);
            }
            return block.innerText;
        });
    }

    const token = document.querySelector(".hl.lean .has-info:hover > .keyword:hover");
    if (!token || token.innerText !== "#eval") throw Error("Expected a hovered #eval");
    const region = token.parentElement;
    await Promise.all(region.getAnimations({subtree: true})
        .filter(a => a.effect.getTiming().iterations === 1).map(a => a.finished));

    function luminance(rgb) {
        if (!rgb.startsWith("rgb(")) throw Error("Expected an opaque color, got " + rgb);
        const [r, g, b] = rgb.match(/\d+/g).map(channel => {
            const s = Number(channel) / 255;
            return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
        });
        return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }
    const style = getComputedStyle(token);
    const background = style.backgroundColor === "rgba(0, 0, 0, 0)"
        ? getComputedStyle(region).backgroundColor : style.backgroundColor;
    const ink = luminance(style.color);
    const fill = luminance(background);
    return (Math.max(ink, fill) + 0.05) / (Math.min(ink, fill) + 0.05);
}

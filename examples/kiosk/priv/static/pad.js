// The signature pad's browser half. This is the one file in this repository
// that CI does not execute: running it needs a browser, and a browser in the
// build is the runtime outside the BEAM that ADR 0016 declined to acquire.
// `Kiosk.Pad` — the half that matters — is tested.
//
// Two rules, and both are canon-v1 §6.7 rather than taste.
//
// 1. Coordinates are NORMALISED to 0..1, never pixels (§6.7.2). Pixels bind a
//    signature to one device; normalised points redraw faithfully at any size.
//    A capture in pixels is refused by the server, and rightly.
//
// 2. NOTHING dynamic is collected (§6.7.4): no pressure, no per-sample timing,
//    no velocity, no tilt. `event.pressure` is available on most of these
//    devices and is deliberately not read. The dispute those data would answer
//    is not the dispute that occurs, and collecting biometric characteristics
//    to identify somebody raises a data-protection question with no offsetting
//    benefit here.
//
// Reduction is NOT done here. It happens once on the server, before the
// digest (§6.7.6); doing it in both places would store one set of points and
// encode another.

const SignaturePad = {
  mounted() {
    const canvas = this.el;
    const context = canvas.getContext("2d");
    let stroke = null;
    const strokes = [];

    const size = () => {
      const box = canvas.getBoundingClientRect();
      canvas.width = Math.round(box.width);
      canvas.height = Math.round(box.height || 200);
      context.lineWidth = 2;
      context.lineCap = "round";
    };

    const at = (event) => {
      const box = canvas.getBoundingClientRect();
      return [(event.clientX - box.left) / box.width, (event.clientY - box.top) / box.height];
    };

    const draw = ([x, y], first) => {
      const point = [x * canvas.width, y * canvas.height];
      if (first) {
        context.beginPath();
        context.moveTo(point[0], point[1]);
      } else {
        context.lineTo(point[0], point[1]);
        context.stroke();
      }
    };

    canvas.addEventListener("pointerdown", (event) => {
      canvas.setPointerCapture(event.pointerId);
      stroke = [at(event)];
      draw(stroke[0], true);
    });

    canvas.addEventListener("pointermove", (event) => {
      if (!stroke) return;
      const point = at(event);
      stroke.push(point);
      draw(point, false);
    });

    const finish = () => {
      if (!stroke) return;
      if (stroke.length > 1) strokes.push(stroke);
      stroke = null;
      this.pushEvent("sign", {
        question: canvas.dataset.question,
        strokes: strokes,
        w: canvas.width,
        h: canvas.height,
      });
    };

    canvas.addEventListener("pointerup", finish);
    canvas.addEventListener("pointercancel", finish);

    size();
    window.addEventListener("resize", size);
  },
};

const csrf = document.querySelector("meta[name='csrf-token']").getAttribute("content");

const liveSocket = new LiveView.LiveSocket("/live", Phoenix.Socket, {
  params: { _csrf_token: csrf },
  hooks: { SignaturePad },
});

liveSocket.connect();

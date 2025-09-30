import QtQuick 2.15
import QtQuick.Window 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

ApplicationWindow {
  id: root
  visible: true
  visibility: Window.FullScreen
  width: Screen.width
  height: Screen.height
  title: "Gemma Chat (tap-only)"

  // ---- Orientation / font scaling ----
  // We render the UI in portrait coordinates. If the window is landscape,
  // we rotate the whole scene by 90° and swap width/height of the viewport.
  property bool autoRotate: true
  property bool needRotate: autoRotate && (root.width > root.height)
  property int  fHdr:  (needRotate ? 30 : 30)  // tweak if you like
  property int  fBody: (needRotate ? 36 : 36)
  property int  fBtn:  (needRotate ? 30 : 30)
  onWidthChanged: Qt.callLater(scrollToEnd)
  onHeightChanged: Qt.callLater(scrollToEnd)

  // ---- Config ----
  property string serverHost: "10.11.99.6:11434"
  property string modelTag:  "gemma3"  // e.g. "gemma3:4b-instruct"
  readonly property string systemHint:
    "You are a helpful assistant on an e-ink tablet without a keyboard. " +
    "Output MUST be a single JSON object ONLY (no extra text, no markdown, no code fences). " +
    "Schema: {\"answer\":\"<=200 words or null\",\"options\":[\"opt1\",\"opt2\",\"opt3\"]}. " +
    "Provide 3–5 options (2–6 words). Never wrap in ``` or say 'json'."

  // Backend conversation (what we send to Ollama)
  property var backendMessages: [ { "role": "system", "content": systemHint } ]

  // UI models
  ListModel { id: msgModel }   // roles: who, msg
  ListModel { id: suggModel }  // role: label

  // Status
  property string statusLine: "Ready"

  // ===== Utils =====
  function addYou(t) { msgModel.append({ who: "you", msg: t }); Qt.callLater(scrollToEnd) }
  function addBot(t) { msgModel.append({ who: "bot", msg: t }); Qt.callLater(scrollToEnd) }
  function scrollToEnd() { chatView.positionViewAtEnd() }
  function uniqueStrings(arr) {
    var seen = {}; var out = [];
    for (var i=0;i<arr.length;i++) { var s = String(arr[i]).trim(); if (s && !seen[s]) { seen[s]=true; out.push(s); } }
    return out;
  }
  function setSuggestions(arr) {
    var uniq = uniqueStrings(arr);
    suggModel.clear();
    for (var i=0;i<uniq.length;i++) suggModel.append({ label: uniq[i] });
  }

  // Strip code fences and extract first balanced { ... } JSON object
  function extractJSONObject(text) {
    var t = String(text || "");
    // remove any ```...``` fences (with optional language tag)
    t = t.replace(/```[a-zA-Z]*\s*/g, "").replace(/```/g, "").trim();
    // quick win: direct parse
    try { return JSON.parse(t); } catch (e) {}
    // fallback: find first balanced brace block
    var start = t.indexOf("{");
    if (start >= 0) {
      var depth = 0;
      for (var i = start; i < t.length; i++) {
        var c = t[i];
        if (c === "{") depth++;
        else if (c === "}") {
          depth--;
          if (depth === 0) {
            var cand = t.slice(start, i + 1);
            try { return JSON.parse(cand); } catch (e2) {}
          }
        }
      }
    }
    return null;
  }

  // ===== Core HTTP (non-streaming) =====
  function callChat(body, onDone) {
    var xhr = new XMLHttpRequest();
    xhr.open("POST", "http://" + serverHost + "/api/chat");
    xhr.setRequestHeader("Content-Type", "application/json");
    xhr.onreadystatechange = function() {
      if (xhr.readyState === XMLHttpRequest.DONE) {
        statusLine = "HTTP " + xhr.status;
        if (xhr.status >= 200 && xhr.status < 300) onDone(null, xhr.responseText);
        else onDone("HTTP " + xhr.status + ": " + xhr.responseText, null);
      }
    }
    xhr.onerror = function() { onDone("Network error", null); }
    xhr.send(JSON.stringify(body));
  }

  function parseAnswerOptions(respText) {
    var result = { answer: null, options: [] };
    try {
      var outer = JSON.parse(respText);
      var content = (outer && outer.message && outer.message.content) ? outer.message.content : "";
      var obj = extractJSONObject(content);
      if (obj) {
        if (obj.hasOwnProperty("answer")) result.answer = (obj.answer === null ? null : String(obj.answer));
        if (obj.options && obj.options.length) {
          for (var i=0;i<obj.options.length;i++) result.options.push(String(obj.options[i]));
        }
      } else {
        // no JSON inside: treat content as answer
        result.answer = content;
      }
    } catch (e) {
      result.answer = "(parse error)";
    }
    return result;
  }

  function postChat() {
    statusLine = "Thinking…";
    const body = { model: modelTag, stream: false, messages: backendMessages };
    callChat(body, function(err, respText) {
      if (err) { addBot(err); return; }
      var r = parseAnswerOptions(respText);
      if (r.answer && r.answer.length) {
        addBot(r.answer);
        backendMessages.push({ role: "assistant", content: r.answer });
      }
      if (r.options && r.options.length) setSuggestions(r.options);
      else postOptionsOnly();
    });
  }

  function postOptionsOnly() {
    statusLine = "Getting suggestions…";
    const prompt = "Reply ONLY with JSON {\"answer\":null,\"options\":[\"…\",\"…\",\"…\"]} based on the ongoing chat.";
    const body = {
      model: modelTag, stream: false,
      messages: backendMessages.concat([{ role: "user", content: prompt }])
    };
    callChat(body, function(err, respText) {
      if (err) { setSuggestions(["Retry", "Change model", "Check server"]); addBot(err); return; }
      var r = parseAnswerOptions(respText);
      if (r.options && r.options.length) setSuggestions(r.options);
      else setSuggestions(["Explain this", "Summarize", "Give examples"]);
    });
  }

  function tapSuggestion(text) {
    const t = String(text).trim();
    if (!t.length) return;
    addYou(t);
    backendMessages.push({ role: "user", content: t });
    postChat();
  }

  // Initial prompt + starter suggestions
  Component.onCompleted: {
    addBot("Gemma chat ready. Tap a suggestion below to begin.");
    postOptionsOnly();
  }

  // ====== Rotated portrait viewport ======
  Item {
    id: stage
    anchors.fill: parent

    // a portrait-shaped viewport centered in the screen;
    // when rotating, swap logical width/height
    Item {
      id: viewport
      anchors.centerIn: parent
      width: needRotate ? parent.height : parent.width
      height: needRotate ? parent.width  : parent.height
      transform: Rotation {
        angle: needRotate ? 90 : 0
        origin.x: viewport.width  / 2
        origin.y: viewport.height / 2
      }

      // ================= UI =================
      ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 18

        // Header / status
        RowLayout {
          Layout.fillWidth: true
          spacing: 16
          Text { text: "Host:";  font.pixelSize: fHdr }
          Text {
            text: serverHost; font.pixelSize: fHdr; elide: Text.ElideRight
            Layout.fillWidth: true
          }
          Text { text: "Model:"; font.pixelSize: fHdr }
          Text { text: modelTag; font.pixelSize: fHdr }
          Button {
            text: "More"; font.pixelSize: fHdr
            onClicked: postOptionsOnly()
          }
        }

        Rectangle { Layout.fillWidth: true; height: 2; color: "#000"; opacity: 0.15 }

        // Chat log
        ScrollView {
          Layout.fillWidth: true
          Layout.fillHeight: true
          clip: true

          ListView {
            id: chatView
            model: msgModel
            spacing: 16
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            delegate: Item {
              width: chatView.width
              implicitHeight: bubble.implicitHeight

              Rectangle {
                id: bubble
                anchors.left: parent.left
                anchors.right: parent.right
                color: (who === "you") ? "#e9e9e9" : "#ffffff"
                radius: 8
                border.width: 1
                border.color: "#c9c9c9"
                implicitHeight: contentCol.implicitHeight + 32

                Column {
                  id: contentCol
                  anchors.fill: parent
                  anchors.margins: 16
                  spacing: 6

                  Text {
                    text: (who === "you") ? "You" : "Bot"
                    font.pixelSize: fHdr
                    font.bold: true
                    wrapMode: Text.NoWrap
                  }
                  Text {
                    text: msg
                    wrapMode: Text.WordWrap
                    font.pixelSize: fBody
                    width: parent.width
                  }
                }
              }
            }
          }
        }

        // Suggestions (tap-only)
        Flow {
          Layout.fillWidth: true
          spacing: 12
          Repeater {
            model: suggModel
            Button {
              text: label
              font.pixelSize: fBtn
              onClicked: tapSuggestion(label)
            }
          }
        }

        // Status line
        Text {
          Layout.fillWidth: true
          text: statusLine
          font.pixelSize: fHdr - 4
          color: "#666666"
          elide: Text.ElideRight
        }
      }
    }
  }
}

# Messages for iPhone

A reader for a message archive kept on your own computer. The app talks only to that computer, over your own private
network (and, to show previews of links in messages, to the pages they lead to: that can be turned off). This project has the app's code and made-up conversations for testing; it holds no real ones.

- `core/`: the rules for reading and drawing conversations, in JavaScript (run on the phone by JavaScriptCore)
- `Sources/`: the app, its widgets and its share sheet, in Swift
- `mock/`: a pretend computer with made-up people, for tests
- `Tests/`: drives the app on a simulated iPhone

`node core/test-core.js` checks the core. `node mock/server.js` starts the pretend computer (the code is 1234 5678).
The emoji in `mock/media/twemoji` are [Twemoji](https://github.com/jdecked/twemoji) (CC-BY 4.0, Twitter, Inc and other contributors).
GitHub's Macs build the app and run the tests (started by hand); the app file is under Releases.

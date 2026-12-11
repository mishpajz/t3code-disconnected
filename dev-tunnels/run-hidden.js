// Windows Script Host JScript. Keep the task running until PowerShell exits and return its status.
var args = WScript.Arguments;
var command = [];
for (var i = 0; i < args.length; i++) {
  command.push('"' + args.Item(i) + '"');
}
var shell = WScript.CreateObject("WScript.Shell");
WScript.Quit(shell.Run(command.join(" "), 0, true));

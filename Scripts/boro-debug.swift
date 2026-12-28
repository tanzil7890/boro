// Sends a command to a Boro launched with --debug. Usage: boro-debug <command>
import Foundation
DistributedNotificationCenter.default().postNotificationName(Notification.Name("app.boroformac.boro.debug"), object: CommandLine.arguments.dropFirst().first ?? "", userInfo: nil, deliverImmediately: true)

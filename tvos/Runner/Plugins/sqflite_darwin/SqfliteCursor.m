// Absorb tvOS copy: sqflite_darwin 2.4.2 (pub.dev), unchanged but for the import below.
// (Foundation imported first: the headers expect it, as SwiftPM provides.)
#import <Foundation/Foundation.h>
#import "SqfliteCursor.h"
#import "SqfliteDarwinImport.h"

@implementation SqfliteCursor

@synthesize cursorId;
@synthesize pageSize;
@synthesize resultSet;

@end

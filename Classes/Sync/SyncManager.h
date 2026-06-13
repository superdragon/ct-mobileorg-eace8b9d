//
//  SyncManager.h
//  MobileOrg
//
//  Created by Richard Moreland on 9/30/09.
//  Copyright 2009 Richard Moreland.
//
//  This program is free software; you can redistribute it and/or
//  modify it under the terms of the GNU General Public License
//  as published by the Free Software Foundation; either version 2
//  of the License, or (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program; if not, write to the Free Software
//  Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.
//

#import <Foundation/Foundation.h>
#import "TransferManagerDelegate.h"

@class ChecksumFileParser;
@class OrgFileParser;
@class EditsFileParser;

// Notification posted when sync completes successfully
extern NSString *const SyncCompleteNotification;
// Notification posted when sync fails or is aborted
extern NSString *const SyncFailedNotification;
// Notification posted when sync starts
extern NSString *const SyncStartedNotification;

typedef enum {
    SyncManagerTransferStateIdle,
    SyncManagerTransferStateDownloadingEditsFile,
    SyncManagerTransferStateUploadingEmptyEditsFile,
    SyncManagerTransferStateUploadingLocalChanges,
    SyncManagerTransferStateDownloadingChecksums,
    SyncManagerTransferStateDownloadingOrgFiles,
    SyncManagerTransferStateSyncing,  // Generic "sync started" marker before specific state is set
} SyncManagerTransferState;

@interface SyncManager : NSObject <TransferManagerDelegate> {
    SyncManagerTransferState currentState;

    ChecksumFileParser *checksumParser;
    OrgFileParser *orgFileParser;
    EditsFileParser *editsFileParser;

    NSMutableArray *downloadedFiles;

    NSString *transferState;
    NSString *transferFilename;
    int progressTotal;
    int progressCurrent;

    bool changedEditsFile;
    bool pendingSyncRequested;
    bool localChangesUploaded;
}

@property (nonatomic, copy) NSString *transferState;
@property (nonatomic, copy) NSString *transferFilename;
@property (nonatomic) int progressTotal;
@property (nonatomic) int progressCurrent;
@property (nonatomic, readonly) bool isSyncing;

+ (SyncManager*)instance;
- (void)sync;
- (void)abort;

- (void)updateStatus;

@end

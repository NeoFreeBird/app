#import "TimelineResponses.h"

// MARK: - Reply order, "Videos for you" and ads in the video feed
//
// X has two network clients. Home and the post page moved to the newer one,
// which reads the answer in the completion handler of a plain data task. The
// older one hands its answers over in a TNLResponseInfo.

%hook NSURLSession

- (NSURLSessionDataTask*)dataTaskWithRequest:(NSURLRequest*)request
                           completionHandler:(id)completionHandler {
    return %orig(request, CompletionHandlerFilteringResponse(request, completionHandler));
}

%end

%hook TNLResponseInfo

- (instancetype)initWithFinalURLRequest:(NSURLRequest*)request
                            URLResponse:(NSURLResponse*)response
                                 source:(NSInteger)source
                                   data:(NSData*)data
                     temporarySavedFile:(id)temporarySavedFile {
    return %orig(request, response, source, FilteredTimelineResponse(request, data),
                     temporarySavedFile);
}

%end

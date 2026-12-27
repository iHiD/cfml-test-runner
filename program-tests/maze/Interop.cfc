component {

    public static function open() {
        static.calls = createObject( "java", "java.io.FileOutputStream" ).init( server.system.environment.INTEROP_CALLS );
        static.replies = createObject( "java", "java.io.BufferedReader" ).init(
            createObject( "java", "java.io.FileReader" ).init( server.system.environment.INTEROP_REPLIES )
        );
        exec( "program_started" );
    }

    public static function exec( required string name ) {
        var line = 0;
        for ( var frame in callStackGet() ) {
            if ( listLast( frame.template, "/" ) == "main.cfs" ) {
                line = frame.lineNumber;
                break;
            }
        }

        var fields = [ name, line ];
        for ( var i = 2; i <= arrayLen( arguments ); i++ ) {
            arrayAppend( fields, toString( arguments[ i ] ) );
        }
        static.calls.write( charsetDecode( arrayToList( fields, chr( 9 ) ) & chr( 10 ), "utf-8" ) );
        static.calls.flush();

        var reply = static.replies.readLine() ?: "";
        var status = listFirst( reply, chr( 9 ) );
        if ( status == "done" ) {
            stop( 0 );
        }
        if ( status != "ok" ) {
            stop( 1 );
        }

        return listRest( reply, chr( 9 ) );
    }

    private static function stop( required numeric code ) {
        getBoxContext().getRequestContext().flushBuffer( true );
        cliExit( code );
    }

}

#include "HTMLNormalizer.h"
#include <libxml/HTMLparser.h>
#include <libxml/tree.h>
#include <stdlib.h>
#include <string.h>

char *LORNormalizeHTML(const char *html, int length) {
    htmlDocPtr doc = htmlReadMemory(html, length, NULL, "UTF-8", HTML_PARSE_RECOVER | HTML_PARSE_NONET | HTML_PARSE_NOERROR | HTML_PARSE_NOWARNING);
    if (!doc) return NULL;
    // Serialize as well-formed XML for Readability's standalone DOM parser.
    // libxml repairs optional closing tags and normalizes HTML void elements.
    doc->type = XML_DOCUMENT_NODE;
    xmlChar *buffer = NULL;
    int size = 0;
    xmlDocDumpMemoryEnc(doc, &buffer, &size, "UTF-8");
    char *result = NULL;
    if (buffer && size > 0) {
        result = malloc((size_t)size + 1);
        if (result) { memcpy(result, buffer, (size_t)size); result[size] = 0; }
    }
    xmlFree(buffer); xmlFreeDoc(doc);
    return result;
}
void LORFreeHTML(char *html) { free(html); }
